-- =====================================================================
-- ST0525 DBS CA1 - Stored procedures & functions: REVIEW and COMMENT
--
-- Error convention (the backend maps err.code to an HTTP status):
--   22023 invalid_parameter_value  -> 400 Bad Request
--   42501 insufficient_privilege   -> 403 Forbidden
--   P0002 no_data_found            -> 404 Not Found
--   23505 unique_violation         -> 409 Conflict
-- Every message is written for the user, so the app can show it as is.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Helper: raise 404 if the member does not exist
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.assert_member_exists(p_member_id INTEGER)
RETURNS VOID
LANGUAGE plpgsql STABLE AS $$
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member % does not exist.', COALESCE(p_member_id::TEXT, '(null)')
            USING ERRCODE = 'P0002';
    END IF;
END;
$$;


-- =====================================================================
-- REVIEW
-- =====================================================================

-- ---------------------------------------------------------------------
-- create_review
--   The member must have a COMPLETED order that contains the product.
--   EXISTS is used because a member can buy the same product in several
--   orders, and a JOIN would return duplicate rows.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.create_review(
    p_member_id   INTEGER,
    p_product_id  INTEGER,
    p_rating      INTEGER,
    p_review_text TEXT,
    INOUT p_review_id INTEGER DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_text TEXT := btrim(p_review_text);
BEGIN
    PERFORM public.assert_member_exists(p_member_id);

    IF p_product_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.product WHERE id = p_product_id) THEN
        RAISE EXCEPTION 'Product % does not exist.', COALESCE(p_product_id::TEXT, '(null)')
            USING ERRCODE = 'P0002';
    END IF;

    IF p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.' USING ERRCODE = '22023';
    END IF;

    IF v_text IS NULL OR v_text = '' THEN
        RAISE EXCEPTION 'Review text cannot be empty.' USING ERRCODE = '22023';
    ELSIF char_length(v_text) > 1000 THEN
        RAISE EXCEPTION 'Review text cannot exceed 1000 characters.' USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.sale_order so
        JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
        WHERE so.member_id = p_member_id
          AND soi.product_id = p_product_id
          AND so.status = 'COMPLETED'
    ) THEN
        RAISE EXCEPTION 'You can only review products from your completed orders.'
            USING ERRCODE = '42501';
    END IF;

    IF EXISTS (SELECT 1 FROM public.review WHERE member_id = p_member_id AND product_id = p_product_id) THEN
        RAISE EXCEPTION 'You have already reviewed this product. Update your existing review instead.'
            USING ERRCODE = '23505';
    END IF;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (p_member_id, p_product_id, p_rating, v_text)
    RETURNING id INTO p_review_id;

EXCEPTION
    -- Two requests at the same moment can both pass the EXISTS check.
    -- The UNIQUE constraint still stops the second one.
    WHEN unique_violation THEN
        RAISE EXCEPTION 'You have already reviewed this product. Update your existing review instead.'
            USING ERRCODE = '23505';
END;
$$;


-- ---------------------------------------------------------------------
-- update_review
--   Rating or text can be left NULL to keep the current value,
--   but at least one of them must be supplied.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.update_review(
    p_member_id   INTEGER,
    p_review_id   INTEGER,
    p_rating      INTEGER DEFAULT NULL,
    p_review_text TEXT    DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_owner INTEGER;
    v_text  TEXT := btrim(p_review_text);
BEGIN
    PERFORM public.assert_member_exists(p_member_id);

    SELECT member_id INTO v_owner FROM public.review WHERE id = p_review_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', COALESCE(p_review_id::TEXT, '(null)')
            USING ERRCODE = 'P0002';
    END IF;

    IF v_owner <> p_member_id THEN
        RAISE EXCEPTION 'You can only update your own reviews.' USING ERRCODE = '42501';
    END IF;

    IF p_rating IS NULL AND (v_text IS NULL OR v_text = '') THEN
        RAISE EXCEPTION 'Provide a new rating and/or review text.' USING ERRCODE = '22023';
    END IF;

    IF p_rating IS NOT NULL AND p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.' USING ERRCODE = '22023';
    END IF;

    IF char_length(v_text) > 1000 THEN
        RAISE EXCEPTION 'Review text cannot exceed 1000 characters.' USING ERRCODE = '22023';
    END IF;

    UPDATE public.review
    SET rating      = COALESCE(p_rating, rating),
        review_text = COALESCE(NULLIF(v_text, ''), review_text),
        updated_at  = NOW()
    WHERE id = p_review_id;
END;
$$;


-- ---------------------------------------------------------------------
-- delete_review
--   Deletes the review and all of its comments, including nested replies.
--   The comments are deleted explicitly so the count can be returned.
--   ON DELETE CASCADE on the FK is a second safeguard.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.delete_review(
    p_member_id INTEGER,
    p_review_id INTEGER,
    INOUT p_comments_deleted INTEGER DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_owner INTEGER;
BEGIN
    PERFORM public.assert_member_exists(p_member_id);

    SELECT member_id INTO v_owner FROM public.review WHERE id = p_review_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', COALESCE(p_review_id::TEXT, '(null)')
            USING ERRCODE = 'P0002';
    END IF;

    IF v_owner <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own reviews.' USING ERRCODE = '42501';
    END IF;

    DELETE FROM public.comment WHERE review_id = p_review_id;
    GET DIAGNOSTICS p_comments_deleted = ROW_COUNT;

    DELETE FROM public.review WHERE id = p_review_id;
END;
$$;


-- ---------------------------------------------------------------------
-- get_reviews: all reviews written by one member, newest activity first
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_reviews(p_member_id INTEGER)
RETURNS TABLE (
    review_id     INTEGER,
    product_id    INTEGER,
    product_name  VARCHAR,
    rating        SMALLINT,
    review_text   VARCHAR,
    created_at    TIMESTAMP,
    updated_at    TIMESTAMP,
    comment_count BIGINT
)
LANGUAGE plpgsql STABLE AS $$
BEGIN
    PERFORM public.assert_member_exists(p_member_id);

    RETURN QUERY
    SELECT r.id, r.product_id, p.name, r.rating, r.review_text,
           r.created_at, r.updated_at,
           COUNT(c.id) FILTER (WHERE NOT c.is_deleted)
    FROM public.review r
    JOIN public.product p      ON p.id = r.product_id
    LEFT JOIN public.comment c ON c.review_id = r.id
    WHERE r.member_id = p_member_id
    GROUP BY r.id, p.name
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;


-- =====================================================================
-- COMMENT
-- =====================================================================

-- ---------------------------------------------------------------------
-- create_comment
--   Rules:
--   * Any member except the review author may post a top-level comment.
--   * The review author may only REPLY, and only to other members' comments.
--   * A reply's parent must be on the same review and must not be deleted.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.create_comment(
    p_member_id         INTEGER,
    p_review_id         INTEGER,
    p_comment_text      TEXT,
    p_parent_comment_id INTEGER DEFAULT NULL,
    INOUT p_comment_id  INTEGER DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_text          TEXT := btrim(p_comment_text);
    v_review_author INTEGER;
    v_parent        RECORD;
BEGIN
    PERFORM public.assert_member_exists(p_member_id);

    SELECT member_id INTO v_review_author FROM public.review WHERE id = p_review_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', COALESCE(p_review_id::TEXT, '(null)')
            USING ERRCODE = 'P0002';
    END IF;

    IF v_text IS NULL OR v_text = '' THEN
        RAISE EXCEPTION 'Comment cannot be empty.' USING ERRCODE = '22023';
    ELSIF char_length(v_text) > 500 THEN
        RAISE EXCEPTION 'Comment cannot exceed 500 characters.' USING ERRCODE = '22023';
    END IF;

    IF p_parent_comment_id IS NULL THEN
        -- top-level comment
        IF v_review_author = p_member_id THEN
            RAISE EXCEPTION 'You cannot post a top-level comment on your own review. You can reply to other members'' comments instead.'
                USING ERRCODE = '42501';
        END IF;
    ELSE
        -- reply
        SELECT id, review_id, member_id, is_deleted INTO v_parent
        FROM public.comment WHERE id = p_parent_comment_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'The comment you are replying to does not exist.' USING ERRCODE = 'P0002';
        END IF;
        IF v_parent.review_id <> p_review_id THEN
            RAISE EXCEPTION 'The comment you are replying to belongs to a different review.' USING ERRCODE = '22023';
        END IF;
        IF v_parent.is_deleted THEN
            RAISE EXCEPTION 'You cannot reply to a deleted comment.' USING ERRCODE = '22023';
        END IF;
        IF v_review_author = p_member_id AND v_parent.member_id = p_member_id THEN
            RAISE EXCEPTION 'As the review author, you can only reply to comments from other members.'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, v_text)
    RETURNING id INTO p_comment_id;
END;
$$;


-- ---------------------------------------------------------------------
-- get_comments
--   Returns comment threads in display order, using a recursive CTE.
--   Pass ONE of:
--     p_review_id  -> the thread of one review
--     p_product_id -> threads of every review of a product. The product page
--                     needs only one query this way, not one query per review.
--   Each row includes depth (for indentation) and sort_path (array of
--   ancestor ids) so the front end can render the tree in order.
--   Soft-deleted comments are returned as "[deleted]" only when they still
--   have replies, so their replies keep their place in the tree.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_comments(
    p_review_id  INTEGER DEFAULT NULL,
    p_product_id INTEGER DEFAULT NULL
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
    created_at        TIMESTAMP,
    sort_path         INTEGER[]
)
LANGUAGE plpgsql STABLE AS $$
BEGIN
    IF (p_review_id IS NULL) = (p_product_id IS NULL) THEN
        RAISE EXCEPTION 'Provide exactly one of review id or product id.' USING ERRCODE = '22023';
    END IF;

    IF p_review_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.review r WHERE r.id = p_review_id) THEN
        RAISE EXCEPTION 'Review % does not exist.', p_review_id USING ERRCODE = 'P0002';
    END IF;

    IF p_product_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.product p WHERE p.id = p_product_id) THEN
        RAISE EXCEPTION 'Product % does not exist.', p_product_id USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    WITH RECURSIVE target_reviews AS (
        SELECT r.id, r.member_id AS author_id
        FROM public.review r
        WHERE (p_review_id  IS NOT NULL AND r.id = p_review_id)
           OR (p_product_id IS NOT NULL AND r.product_id = p_product_id)
    ),
    thread AS (
        -- anchor: top-level comments
        SELECT c.id, c.review_id, c.parent_comment_id, c.member_id, c.comment_text,
               c.is_deleted, c.created_at, 0 AS depth, ARRAY[c.id] AS path
        FROM public.comment c
        JOIN target_reviews tr ON tr.id = c.review_id
        WHERE c.parent_comment_id IS NULL

        UNION ALL

        -- recursive step: replies to rows already in the thread
        SELECT c.id, c.review_id, c.parent_comment_id, c.member_id, c.comment_text,
               c.is_deleted, c.created_at, t.depth + 1, t.path || c.id
        FROM public.comment c
        JOIN thread t ON c.parent_comment_id = t.id
    )
    SELECT t.id,
           t.review_id,
           t.parent_comment_id,
           CASE WHEN t.is_deleted THEN NULL ELSE t.member_id END,
           CASE WHEN t.is_deleted THEN NULL ELSE m.username END,
           CASE WHEN t.is_deleted THEN '[deleted]'::VARCHAR ELSE t.comment_text END,
           t.is_deleted,
           (NOT t.is_deleted AND t.member_id = tr.author_id),
           t.depth,
           (SELECT COUNT(*) FROM public.comment ch WHERE ch.parent_comment_id = t.id AND NOT ch.is_deleted),
           t.created_at,
           t.path
    FROM thread t
    JOIN target_reviews tr ON tr.id = t.review_id
    JOIN public.member m   ON m.id = t.member_id
    ORDER BY t.review_id, t.path;   -- ids increase over time, so path order = oldest-first, depth-first
END;
$$;


-- ---------------------------------------------------------------------
-- delete_comment
--   Only the author can delete. Deletion depends on whether the comment has replies:
--   * no replies  -> HARD delete. Any soft-deleted ancestors left with no
--                    replies are then removed as well.
--   * has replies -> SOFT delete. The text is wiped and the row stays as a
--                    "[deleted]" placeholder, so other members' replies
--                    are not lost.
--   Returns p_mode = 'HARD' or 'SOFT' so the UI can say what happened.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE public.delete_comment(
    p_member_id  INTEGER,
    p_comment_id INTEGER,
    INOUT p_mode TEXT DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_c      RECORD;
    v_parent INTEGER;
BEGIN
    PERFORM public.assert_member_exists(p_member_id);

    SELECT id, member_id, parent_comment_id, is_deleted INTO v_c
    FROM public.comment WHERE id = p_comment_id FOR UPDATE;

    IF NOT FOUND OR v_c.is_deleted THEN
        RAISE EXCEPTION 'Comment % does not exist.', COALESCE(p_comment_id::TEXT, '(null)')
            USING ERRCODE = 'P0002';
    END IF;

    IF v_c.member_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own comments.' USING ERRCODE = '42501';
    END IF;

    IF EXISTS (SELECT 1 FROM public.comment WHERE parent_comment_id = p_comment_id) THEN
        UPDATE public.comment
        SET is_deleted = TRUE, comment_text = NULL, deleted_at = NOW()
        WHERE id = p_comment_id;
        p_mode := 'SOFT';
    ELSE
        DELETE FROM public.comment WHERE id = p_comment_id;
        p_mode := 'HARD';

        -- Remove soft-deleted ancestors that no longer have any replies.
        v_parent := v_c.parent_comment_id;
        WHILE v_parent IS NOT NULL LOOP
            DELETE FROM public.comment
            WHERE id = v_parent
              AND is_deleted
              AND NOT EXISTS (SELECT 1 FROM public.comment WHERE parent_comment_id = v_parent)
            RETURNING parent_comment_id INTO v_parent;
            EXIT WHEN NOT FOUND;
        END LOOP;
    END IF;
END;
$$;
