-- =====================================================================
-- ST0525 DBS CA1 - Stored Procedures & Functions: REVIEW and COMMENT
-- Run after 01_review_comment_tables.sql
-- All validation is done here so the rules apply whether the routine
-- is called from the application or directly in pgAdmin.
-- =====================================================================


-- Remove older versions first, so re-running this file never leaves
-- two versions of the same routine with different parameter types.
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

-- ---------------------------------------------------------------------
-- create_review
-- A member can only review a product from one of his COMPLETED orders,
-- and only once per product.
-- CALL create_review(member_id, product_id, rating, review_text, NULL);
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.create_review(
    IN  p_member_id   INTEGER,
    IN  p_product_id  INTEGER,
    IN  p_rating      INTEGER,
    IN  p_review_text VARCHAR,
    OUT p_review_id   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_text  VARCHAR;
    v_check INTEGER;
    v_count INTEGER;
BEGIN
    v_text := TRIM(p_review_text);

    -- 1. Member and product must exist
    SELECT id INTO v_check FROM public.member WHERE id = p_member_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member % does not exist.', p_member_id;
    END IF;

    SELECT id INTO v_check FROM public.product WHERE id = p_product_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product % does not exist.', p_product_id;
    END IF;

    -- 2. Rating and review text
    IF p_rating IS NULL OR p_rating < 1 OR p_rating > 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.';
    END IF;

    IF v_text IS NULL OR LENGTH(v_text) = 0 THEN
        RAISE EXCEPTION 'Review text cannot be empty.';
    ELSIF LENGTH(v_text) > 1000 THEN
        RAISE EXCEPTION 'Review text cannot exceed 1000 characters.';
    END IF;

    -- 3. Member must have a COMPLETED order that contains this product
    SELECT COUNT(*) INTO v_count
    FROM public.sale_order so
    JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
    WHERE so.member_id = p_member_id
      AND soi.product_id = p_product_id
      AND so.status = 'COMPLETED';

    IF v_count = 0 THEN
        RAISE EXCEPTION 'You can only review products from your completed orders.';
    END IF;

    -- 4. One review per member per product
    SELECT id INTO v_check
    FROM public.review
    WHERE member_id = p_member_id AND product_id = p_product_id;

    IF FOUND THEN
        RAISE EXCEPTION 'You have already reviewed this product. Please update your existing review instead.';
    END IF;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (p_member_id, p_product_id, p_rating, v_text);

    -- (member_id, product_id) is unique, so this returns the new review
    SELECT id INTO p_review_id
    FROM public.review
    WHERE member_id = p_member_id AND product_id = p_product_id;
END;
$$;


-- ---------------------------------------------------------------------
-- update_review
-- Only the owner can update. Pass NULL to keep the current rating or text.
-- CALL update_review(member_id, review_id, rating, review_text);
-- ---------------------------------------------------------------------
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
    v_text := TRIM(p_review_text);
    IF v_text = '' THEN
        v_text := NULL;
    END IF;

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

    UPDATE public.review
    SET rating      = COALESCE(p_rating, rating),
        review_text = COALESCE(v_text, review_text),
        updated_at  = CURRENT_TIMESTAMP
    WHERE id = p_review_id;
END;
$$;


-- ---------------------------------------------------------------------
-- delete_review
-- Only the owner can delete. The comments on the review are removed by
-- the ON DELETE CASCADE on comment.review_id.
-- CALL delete_review(member_id, review_id, NULL);
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.delete_review(
    IN  p_member_id        INTEGER,
    IN  p_review_id        INTEGER,
    OUT p_comments_deleted INTEGER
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

    SELECT COUNT(*) INTO p_comments_deleted
    FROM public.comment
    WHERE review_id = p_review_id;

    DELETE FROM public.review WHERE id = p_review_id;
END;
$$;


-- ---------------------------------------------------------------------
-- get_reviews: all reviews written by a member
-- SELECT * FROM get_reviews(member_id);
-- ---------------------------------------------------------------------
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

-- ---------------------------------------------------------------------
-- get_comment_depth: how many levels a comment is nested
-- 0 = top-level comment, 1 = reply, 2 = reply to a reply, ...
-- ---------------------------------------------------------------------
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

    -- Walk up the parent chain until the top-level comment is reached
    WHILE v_parent_id IS NOT NULL LOOP
        v_depth := v_depth + 1;

        SELECT parent_comment_id INTO v_parent_id
        FROM public.comment
        WHERE id = v_parent_id;
    END LOOP;

    RETURN v_depth;
END;
$$;


-- ---------------------------------------------------------------------
-- create_comment
-- Top-level comment: p_parent_comment_id = NULL (not allowed for the
-- review author). Reply: p_parent_comment_id = id of the comment replied to.
-- CALL create_comment(member_id, review_id, comment_text, parent_comment_id, NULL);
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.create_comment(
    IN  p_member_id         INTEGER,
    IN  p_review_id         INTEGER,
    IN  p_comment_text      VARCHAR,
    IN  p_parent_comment_id INTEGER,
    OUT p_comment_id        INTEGER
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
        -- Top-level comment
        IF v_review_author = p_member_id THEN
            RAISE EXCEPTION 'You cannot post a top-level comment on your own review. You can reply to comments from other members instead.';
        END IF;
    ELSE
        -- Reply to another comment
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
        IF v_review_author = p_member_id AND v_parent_member_id = p_member_id THEN
            RAISE EXCEPTION 'As the review author, you can only reply to comments from other members.';
        END IF;
    END IF;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, v_text);

    -- Newest comment by this member on this review
    SELECT MAX(id) INTO p_comment_id
    FROM public.comment
    WHERE review_id = p_review_id AND member_id = p_member_id;
END;
$$;


-- ---------------------------------------------------------------------
-- get_comments: comments for ONE review, or for ALL reviews of a product.
-- Pass exactly one id and NULL for the other.
-- SELECT * FROM get_comments(review_id, NULL);
-- SELECT * FROM get_comments(NULL, product_id);
-- ---------------------------------------------------------------------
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
           -- hide who wrote a deleted comment
           CASE WHEN c.is_deleted = TRUE THEN NULL ELSE c.member_id END,
           CASE WHEN c.is_deleted = TRUE THEN NULL ELSE m.username END,
           c.comment_text,
           c.is_deleted,
           (c.is_deleted = FALSE AND c.member_id = r.member_id),
           public.get_comment_depth(c.id),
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


-- ---------------------------------------------------------------------
-- delete_comment
-- Only the owner can delete.
--   * Comment has replies -> SOFT delete: kept as '[deleted]' so the
--     replies under it still make sense.
--   * Comment has no replies -> HARD delete. Any '[deleted]' parents
--     that are left with no replies are then removed as well.
-- CALL delete_comment(member_id, comment_id, NULL);
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.delete_comment(
    IN  p_member_id  INTEGER,
    IN  p_comment_id INTEGER,
    OUT p_mode       VARCHAR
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
        UPDATE public.comment
        SET is_deleted   = TRUE,
            comment_text = '[deleted]',
            deleted_at   = CURRENT_TIMESTAMP
        WHERE id = p_comment_id;
        p_mode := 'SOFT';
    ELSE
        DELETE FROM public.comment WHERE id = p_comment_id;
        p_mode := 'HARD';

        -- Clean up '[deleted]' parents that no longer have any replies
        LOOP
            EXIT WHEN v_parent_id IS NULL;

            SELECT parent_comment_id, is_deleted
            INTO v_next_parent, v_parent_del
            FROM public.comment
            WHERE id = v_parent_id;

            EXIT WHEN NOT FOUND OR v_parent_del = FALSE;

            SELECT COUNT(*) INTO v_reply_count
            FROM public.comment
            WHERE parent_comment_id = v_parent_id;

            EXIT WHEN v_reply_count > 0;

            DELETE FROM public.comment WHERE id = v_parent_id;
            v_parent_id := v_next_parent;
        END LOOP;
    END IF;
END;
$$;
