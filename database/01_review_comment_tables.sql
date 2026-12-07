-- =====================================================================
-- ST0525 DBS CA1 - Additional entities: REVIEW and COMMENT
-- =====================================================================

DROP TABLE IF EXISTS public.comment CASCADE;
DROP TABLE IF EXISTS public.review  CASCADE;

-- REVIEW: one member's rating and text for a product they bought
CREATE TABLE public.review (
    id           SERIAL        PRIMARY KEY,
    member_id    INTEGER       NOT NULL,
    product_id   INTEGER       NOT NULL,
    rating       INTEGER       NOT NULL,
    review_text  VARCHAR(1000) NOT NULL,
    created_at   TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_review_member  FOREIGN KEY (member_id)  REFERENCES public.member(id),
    CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES public.product(id),
    CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id),
    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT chk_review_text_not_blank CHECK (LENGTH(TRIM(review_text)) > 0)
);

-- COMMENT: a comment on a review, or a reply to another comment
CREATE TABLE public.comment (
    id                 SERIAL       PRIMARY KEY,
    review_id          INTEGER      NOT NULL,
    member_id          INTEGER      NOT NULL,
    parent_comment_id  INTEGER      NULL,
    comment_text       VARCHAR(500) NOT NULL,
    is_deleted         BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at         TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at         TIMESTAMP    NULL,

    CONSTRAINT fk_comment_review FOREIGN KEY (review_id)
        REFERENCES public.review(id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id)
        REFERENCES public.member(id),
    CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id)
        REFERENCES public.comment(id) ON DELETE CASCADE
);
