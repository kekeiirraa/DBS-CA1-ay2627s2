-- =====================================================================
-- Stored Procedures & Functions: REVIEW and COMMENT
-- =====================================================================

-- Drop old versions first so re-running never leaves duplicates
DROP PROCEDURE IF EXISTS public.create_review(INTEGER, INTEGER, INTEGER, TEXT);
DROP PROCEDURE IF EXISTS public.create_review(INTEGER, INTEGER, INTEGER, VARCHAR);
DROP PROCEDURE IF EXISTS public.update_review(INTEGER, INTEGER, INTEGER, TEXT);
DROP PROCEDURE IF EXISTS public.update_review(INTEGER, INTEGER, INTEGER, VARCHAR);
DROP PROCEDURE IF EXISTS public.delete_review(INTEGER, INTEGER);
DROP FUNCTION  IF EXISTS public.get_reviews(INTEGER);
DROP PROCEDURE IF EXISTS public.create_comment(INTEGER, INTEGER, TEXT, INTEGER);
DROP PROCEDURE IF EXISTS public.create_comment(INTEGER, INTEGER, VARCHAR, INTEGER);
DROP FUNCTION  IF EXISTS public.get_comments(INTEGER, INTEGER);
DROP PROCEDURE IF EXISTS public.delete_comment(INTEGER, INTEGER);


-- =====================================================================
-- REVIEW
-- =====================================================================

-- create_review: add a review for a product from a COMPLETED order
-- CALL create_review(member_id, product_id, rating, review_text, NULL);
CREATE OR REPLACE PROCEDURE public.create_review(
    IN  p_member_id   INTEGER,
    IN  p_product_id  INTEGER,
    IN  p_rating      INTEGER,
    IN  p_review_text VARCHAR,
    OUT p_review_id   INTEGER          -- id of the new review
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_text  VARCHAR;
    v_check INTEGER;
    v_count INTEGER;
BEGIN
    v_text := TRIM(p_review_text);

    -- Member and product must exist
    SELECT id INTO v_check FROM public.member WHERE id = p_member_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member % does not exist.', p_member_id;
    END IF;

    SELECT id INTO v_check FROM public.product WHERE id = p_product_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product % does not exist.', p_product_id;
    END IF;

    -- Rating 1-5, text not blank and within 1000 characters
    IF p_rating IS NULL OR p_rating < 1 OR p_rating > 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.';
    END IF;

    IF v_text IS NULL OR LENGTH(v_text) = 0 THEN
        RAISE EXCEPTION 'Review text cannot be empty.';
    ELSIF LENGTH(v_text) > 1000 THEN
        RAISE EXCEPTION 'Review text cannot exceed 1000 characters.';
    END IF;

    -- Must have bought this product in a COMPLETED order
    SELECT COUNT(*) INTO v_count
    FROM public.sale_order so
    JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
    WHERE so.member_id = p_member_id
      AND soi.product_id = p_product_id
      AND so.status = 'COMPLETED';

    IF v_count = 0 THEN
        RAISE EXCEPTION 'You can only review products from your completed orders.';
    END IF;

    -- Only one review per product
    SELECT id INTO v_check
    FROM public.review
    WHERE member_id = p_member_id AND product_id = p_product_id;

    IF FOUND THEN
        RAISE EXCEPTION 'You have already reviewed this product. Please update your existing review instead.';
    END IF;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (p_member_id, p_product_id, p_rating, v_text);

    -- Get the new id (member + product is unique)
    SELECT id INTO p_review_id
    FROM public.review
    WHERE member_id = p_member_id AND product_id = p_product_id;
END;
$$;


-- update_review: owner changes rating and/or text (NULL = keep current)
-- CALL update_review(member_id, review_id, rating, review_text);
CREATE OR REPLACE PROCEDURE public.update_review(
    IN p_member_id   INTEGER,
    IN p_review_id   INTEGER,
    IN p_rating      INTEGER,
    IN p_review_text VARCHAR
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_owner INTEGER;
    v_text  VARCHAR;
BEGIN
    -- Blank text is treated as "no change"
    v_text := TRIM(p_review_text);
    IF v_text = '' THEN
        v_text := NULL;
    END IF;

    -- Review must exist and belong to this member
    SELECT member_id INTO v_owner FROM public.review WHERE id = p_review_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', p_review_id;
    END IF;

    IF v_owner <> p_member_id THEN
        RAISE EXCEPTION 'You can only update your own reviews.';
    END IF;

    IF p_rating IS NULL AND v_text IS NULL THEN
        RAISE EXCEPTION 'Please provide a new rating and/or review text.';
    END IF;

    IF p_rating IS NOT NULL AND (p_rating < 1 OR p_rating > 5) THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.';
    END IF;

    IF LENGTH(v_text) > 1000 THEN
        RAISE EXCEPTION 'Review text cannot exceed 1000 characters.';
    END IF;

    -- COALESCE keeps the old value when the new one is NULL
    UPDATE public.review
    SET rating      = COALESCE(p_rating, rating),
        review_text = COALESCE(v_text, review_text),
        updated_at  = CURRENT_TIMESTAMP
    WHERE id = p_review_id;
END;
$$;


-- delete_review: owner deletes a review; its comments go via ON DELETE CASCADE
-- CALL delete_review(member_id, review_id, NULL);
CREATE OR REPLACE PROCEDURE public.delete_review(
    IN  p_member_id        INTEGER,
    IN  p_review_id        INTEGER,
    OUT p_comments_deleted INTEGER     -- how many comments were removed
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_owner INTEGER;
BEGIN
    SELECT member_id INTO v_owner FROM public.review WHERE id = p_review_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', p_review_id;
    END IF;

    IF v_owner <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own reviews.';
    END IF;

    -- Count before deleting, so the app can show it
    SELECT COUNT(*) INTO p_comments_deleted
    FROM public.comment
    WHERE review_id = p_review_id;

    DELETE FROM public.review WHERE id = p_review_id;
END;
$$;


-- get_reviews: all reviews written by a member, newest first
-- SELECT * FROM get_reviews(member_id);
CREATE OR REPLACE FUNCTION public.get_reviews(p_member_id INTEGER)
RETURNS TABLE (
    review_id     INTEGER,
    product_id    INTEGER,
    product_name  VARCHAR,
    rating        INTEGER,
    review_text   VARCHAR,
    created_at    TIMESTAMP,
    updated_at    TIMESTAMP,
    comment_count BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_check INTEGER;
BEGIN
    SELECT id INTO v_check FROM public.member WHERE id = p_member_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member % does not exist.', p_member_id;
    END IF;

    RETURN QUERY
    SELECT r.id, r.product_id, p.name, r.rating, r.review_text,
           r.created_at, r.updated_at,
           -- correlated subquery: active comments on this review
           (SELECT COUNT(*)
            FROM public.comment c
            WHERE c.review_id = r.id AND c.is_deleted = FALSE)
    FROM public.review r
    JOIN public.product p ON p.id = r.product_id
    WHERE r.member_id = p_member_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;


-- =====================================================================
-- COMMENT
-- =====================================================================

-- get_comment_depth: nesting level (0 = top-level, 1 = reply, ...)
CREATE OR REPLACE FUNCTION public.get_comment_depth(p_comment_id INTEGER)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_depth     INTEGER := 0;
    v_parent_id INTEGER;
BEGIN
    SELECT parent_comment_id INTO v_parent_id
    FROM public.comment
    WHERE id = p_comment_id;

    -- Move up one parent at a time until the top-level comment
    WHILE v_parent_id IS NOT NULL LOOP
        v_depth := v_depth + 1;

        SELECT parent_comment_id INTO v_parent_id
        FROM public.comment
        WHERE id = v_parent_id;
    END LOOP;

    RETURN v_depth;
END;
$$;


-- create_comment: parent NULL = top-level comment, otherwise a reply
-- CALL create_comment(member_id, review_id, comment_text, parent_comment_id, NULL);
CREATE OR REPLACE PROCEDURE public.create_comment(
    IN  p_member_id         INTEGER,
    IN  p_review_id         INTEGER,
    IN  p_comment_text      VARCHAR,
    IN  p_parent_comment_id INTEGER,
    OUT p_comment_id        INTEGER    -- id of the new comment
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_text             VARCHAR;
    v_check            INTEGER;
    v_review_author    INTEGER;
    v_parent_review_id INTEGER;
    v_parent_member_id INTEGER;
    v_parent_deleted   BOOLEAN;
BEGIN
    v_text := TRIM(p_comment_text);

    SELECT id INTO v_check FROM public.member WHERE id = p_member_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member % does not exist.', p_member_id;
    END IF;

    -- Also get the review author for the rules below
    SELECT member_id INTO v_review_author FROM public.review WHERE id = p_review_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', p_review_id;
    END IF;

    IF v_text IS NULL OR LENGTH(v_text) = 0 THEN
        RAISE EXCEPTION 'Comment cannot be empty.';
    ELSIF LENGTH(v_text) > 500 THEN
        RAISE EXCEPTION 'Comment cannot exceed 500 characters.';
    END IF;

    IF p_parent_comment_id IS NULL THEN
        -- Top-level: review author is not allowed
        IF v_review_author = p_member_id THEN
            RAISE EXCEPTION 'You cannot post a top-level comment on your own review. You can reply to comments from other members instead.';
        END IF;
    ELSE
        -- Reply: parent must exist, be on the same review and not deleted
        SELECT review_id, member_id, is_deleted
        INTO v_parent_review_id, v_parent_member_id, v_parent_deleted
        FROM public.comment
        WHERE id = p_parent_comment_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'The comment you are replying to does not exist.';
        END IF;
        IF v_parent_review_id <> p_review_id THEN
            RAISE EXCEPTION 'The comment you are replying to belongs to a different review.';
        END IF;
        IF v_parent_deleted = TRUE THEN
            RAISE EXCEPTION 'You cannot reply to a deleted comment.';
        END IF;
        -- Review author can only reply to other members
        IF v_review_author = p_member_id AND v_parent_member_id = p_member_id THEN
            RAISE EXCEPTION 'As the review author, you can only reply to comments from other members.';
        END IF;
    END IF;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, v_text);

    -- Newest comment by this member on this review = the one just added
    SELECT MAX(id) INTO p_comment_id
    FROM public.comment
    WHERE review_id = p_review_id AND member_id = p_member_id;
END;
$$;


-- get_comments: pass a review id OR a product id (the other as NULL)
-- SELECT * FROM get_comments(review_id, NULL);
-- SELECT * FROM get_comments(NULL, product_id);
CREATE OR REPLACE FUNCTION public.get_comments(
    p_review_id  INTEGER,
    p_product_id INTEGER
)
RETURNS TABLE (
    comment_id        INTEGER,
    review_id         INTEGER,
    parent_comment_id INTEGER,
    member_id         INTEGER,
    member_username   VARCHAR,
    comment_text      VARCHAR,
    is_deleted        BOOLEAN,
    is_review_author  BOOLEAN,
    depth             INTEGER,
    reply_count       BIGINT,
    created_at        TIMESTAMP
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_check INTEGER;
BEGIN
    -- Exactly one of the two ids must be given
    IF (p_review_id IS NULL AND p_product_id IS NULL)
       OR (p_review_id IS NOT NULL AND p_product_id IS NOT NULL) THEN
        RAISE EXCEPTION 'Provide either a review id or a product id.';
    END IF;

    IF p_review_id IS NOT NULL THEN
        SELECT id INTO v_check FROM public.review WHERE id = p_review_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Review % does not exist.', p_review_id;
        END IF;
    ELSE
        SELECT id INTO v_check FROM public.product WHERE id = p_product_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Product % does not exist.', p_product_id;
        END IF;
    END IF;

    RETURN QUERY
    SELECT c.id,
           c.review_id,
           c.parent_comment_id,
           -- hide the author of a deleted comment
           CASE WHEN c.is_deleted = TRUE THEN NULL ELSE c.member_id END,
           CASE WHEN c.is_deleted = TRUE THEN NULL ELSE m.username END,
           c.comment_text,
           c.is_deleted,
           -- TRUE if written by the review author
           CASE WHEN c.is_deleted = FALSE AND c.member_id = r.member_id
                THEN TRUE ELSE FALSE END,
           public.get_comment_depth(c.id),
           -- correlated subquery: active replies to this comment
           (SELECT COUNT(*)
            FROM public.comment ch
            WHERE ch.parent_comment_id = c.id AND ch.is_deleted = FALSE),
           c.created_at
    FROM public.comment c
    JOIN public.review r ON r.id = c.review_id
    JOIN public.member m ON m.id = c.member_id
    WHERE c.review_id = p_review_id
       OR r.product_id = p_product_id
    ORDER BY c.review_id ASC, c.created_at ASC, c.id ASC;
END;
$$;


-- delete_comment: owner deletes a comment
--   has replies -> SOFT delete (kept as '[deleted]' so replies still make sense)
--   no replies  -> HARD delete, then remove empty '[deleted]' parents
-- CALL delete_comment(member_id, comment_id, NULL);
CREATE OR REPLACE PROCEDURE public.delete_comment(
    IN  p_member_id  INTEGER,
    IN  p_comment_id INTEGER,
    OUT p_mode       VARCHAR           -- 'SOFT' or 'HARD'
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_member_id   INTEGER;
    v_parent_id   INTEGER;
    v_is_deleted  BOOLEAN;
    v_reply_count INTEGER;
    v_next_parent INTEGER;
    v_parent_del  BOOLEAN;
BEGIN
    SELECT member_id, parent_comment_id, is_deleted
    INTO v_member_id, v_parent_id, v_is_deleted
    FROM public.comment
    WHERE id = p_comment_id;

    -- Already soft-deleted counts as not existing
    IF NOT FOUND OR v_is_deleted = TRUE THEN
        RAISE EXCEPTION 'Comment % does not exist.', p_comment_id;
    END IF;

    IF v_member_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own comments.';
    END IF;

    SELECT COUNT(*) INTO v_reply_count
    FROM public.comment
    WHERE parent_comment_id = p_comment_id;

    IF v_reply_count > 0 THEN
        -- SOFT delete
        UPDATE public.comment
        SET is_deleted   = TRUE,
            comment_text = '[deleted]',
            deleted_at   = CURRENT_TIMESTAMP
        WHERE id = p_comment_id;
        p_mode := 'SOFT';
    ELSE
        -- HARD delete
        DELETE FROM public.comment WHERE id = p_comment_id;
        p_mode := 'HARD';

        -- Walk up: remove '[deleted]' parents left with no replies
        LOOP
            EXIT WHEN v_parent_id IS NULL;

            SELECT parent_comment_id, is_deleted
            INTO v_next_parent, v_parent_del
            FROM public.comment
            WHERE id = v_parent_id;

            -- stop at a parent that is still active
            EXIT WHEN NOT FOUND OR v_parent_del = FALSE;

            SELECT COUNT(*) INTO v_reply_count
            FROM public.comment
            WHERE parent_comment_id = v_parent_id;

            -- stop if it still has other replies
            EXIT WHEN v_reply_count > 0;

            DELETE FROM public.comment WHERE id = v_parent_id;
            v_parent_id := v_next_parent;
        END LOOP;
    END IF;
END;
$$;