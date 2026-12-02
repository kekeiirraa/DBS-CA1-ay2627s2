-- =====================================================================
-- ST0525 DBS CA1 - Additional entities: REVIEW and COMMENT
-- Run AFTER the ecommerce database has been restored.
-- Safe to re-run (drops only the two new tables).
-- =====================================================================

DROP TABLE IF EXISTS public.comment CASCADE;
DROP TABLE IF EXISTS public.review  CASCADE;

-- ---------------------------------------------------------------------
-- REVIEW: one member's rating + text for one product
-- ---------------------------------------------------------------------
CREATE TABLE public.review (
    id           SERIAL       PRIMARY KEY,
    member_id    INTEGER      NOT NULL,
    product_id   INTEGER      NOT NULL,
    rating       SMALLINT     NOT NULL,
    review_text  VARCHAR(1000) NOT NULL,
    created_at   TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at   TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_review_member  FOREIGN KEY (member_id)  REFERENCES public.member(id),
    CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES public.product(id),

    -- A member reviews a product once, even if they bought it in several orders.
    -- They edit that review instead of posting duplicates.
    CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id),

    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT chk_review_text_not_blank CHECK (char_length(btrim(review_text)) > 0),
    CONSTRAINT chk_review_dates CHECK (updated_at >= created_at)
);

-- uq_review_member_product already indexes (member_id, product_id), which covers
-- "all reviews of a member". Product pages need a lookup by product_id:
CREATE INDEX idx_review_product ON public.review(product_id);


-- ---------------------------------------------------------------------
-- COMMENT: a comment on a review, or a reply to another comment
-- (self-referencing adjacency list -> unlimited nesting)
-- ---------------------------------------------------------------------
CREATE TABLE public.comment (
    id                 SERIAL      PRIMARY KEY,
    review_id          INTEGER     NOT NULL,
    member_id          INTEGER     NOT NULL,
    parent_comment_id  INTEGER     NULL,          -- NULL = top-level comment
    comment_text       VARCHAR(500) NULL,         -- NULL only once soft-deleted
    is_deleted         BOOLEAN     NOT NULL DEFAULT FALSE,
    created_at         TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    deleted_at         TIMESTAMP WITHOUT TIME ZONE NULL,

    -- Deleting a review removes its whole comment thread.
    CONSTRAINT fk_comment_review FOREIGN KEY (review_id)
        REFERENCES public.review(id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id)
        REFERENCES public.member(id),

    -- Target for the composite FK below.
    CONSTRAINT uq_comment_id_review UNIQUE (id, review_id),

    -- A reply's parent must belong to the SAME review.
    -- The composite key makes the database enforce that rule,
    -- not only the stored procedure.
    CONSTRAINT fk_comment_parent_same_review FOREIGN KEY (parent_comment_id, review_id)
        REFERENCES public.comment(id, review_id) ON DELETE CASCADE,

    CONSTRAINT chk_comment_not_self_parent CHECK (parent_comment_id IS NULL OR parent_comment_id <> id),

    -- Live comments must have text. Soft-deleted comments have their text wiped
    -- and a deleted_at timestamp set.
    CONSTRAINT chk_comment_text_state CHECK (
        (is_deleted = FALSE AND comment_text IS NOT NULL AND char_length(btrim(comment_text)) > 0 AND deleted_at IS NULL)
     OR (is_deleted = TRUE  AND comment_text IS NULL AND deleted_at IS NOT NULL)
    )
);

CREATE INDEX idx_comment_review ON public.comment(review_id);
CREATE INDEX idx_comment_parent ON public.comment(parent_comment_id);
CREATE INDEX idx_comment_member ON public.comment(member_id);
