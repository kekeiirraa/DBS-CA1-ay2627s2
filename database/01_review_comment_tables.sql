-- =====================================================================
-- Additional entities: REVIEW and COMMENT
-- Run this first. Can re-run: drops the 2 tables and recreates them
-- =====================================================================

-- drop comment first since it references review
DROP TABLE IF EXISTS public.comment CASCADE;
DROP TABLE IF EXISTS public.review  CASCADE;

-- REVIEW: a member's rating + text for a product they bought
CREATE TABLE public.review (
    id           SERIAL        PRIMARY KEY,
    member_id    INTEGER       NOT NULL,                 -- who wrote it
    product_id   INTEGER       NOT NULL,                 -- which product
    rating       INTEGER       NOT NULL,                 -- 1 to 5 stars
    review_text  VARCHAR(1000) NOT NULL,
    created_at   TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,  -- changed in update_review

    CONSTRAINT fk_review_member  FOREIGN KEY (member_id)  REFERENCES public.member(id),
    CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES public.product(id),
    -- 1 review per member per product
    CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id),
    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5),
    -- no review with only spaces
    CONSTRAINT chk_review_text_not_blank CHECK (LENGTH(TRIM(review_text)) > 0)
);

-- COMMENT: a comment on a review, or a reply to another comment
CREATE TABLE public.comment (
    id                 SERIAL       PRIMARY KEY,
    review_id          INTEGER      NOT NULL,
    member_id          INTEGER      NOT NULL,              -- who wrote it
    parent_comment_id  INTEGER      NULL,                  -- NULL = top-level, else = reply
    comment_text       VARCHAR(500) NOT NULL,
    is_deleted         BOOLEAN      NOT NULL DEFAULT FALSE, -- TRUE = soft deleted ([deleted])
    created_at         TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at         TIMESTAMP    NULL,                  -- only set when soft deleted

    -- delete a review -> its comments get deleted too
    CONSTRAINT fk_comment_review FOREIGN KEY (review_id)
        REFERENCES public.review(id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id)
        REFERENCES public.member(id),
    -- self-referencing FK (reply -> parent comment)
    CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id)
        REFERENCES public.comment(id) ON DELETE CASCADE
);