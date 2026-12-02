-- =====================================================================
-- Test script: run in pgAdmin Query Tool (or psql), one block at a time,
-- and screenshot the results for the report.
-- Members: 2 = johnsmith, 3 = janetaylor, 4 = mikewong
-- johnsmith (2) has COMPLETED orders for products 1, 3, 5, 11, 17
-- janetaylor (3) has COMPLETED orders for products 2, 5, 7, 8, 11
-- Starts from empty review/comment tables so the ids below are predictable:
--   review 1 = johnsmith/product 5, review 2 = janetaylor/product 5, review 3 = johnsmith/product 1
--   comment 1..4 are created in order in the COMMENT section
-- =====================================================================
TRUNCATE public.comment, public.review RESTART IDENTITY;

-- ---------- REVIEW: success ----------
CALL create_review(2, 5, 5, 'Awesome bottle, keeps water cold all day');
CALL create_review(3, 5, 1, 'Poor - lid leaked');
CALL create_review(2, 1, 4, 'Solid everyday bottle');
SELECT * FROM get_reviews(2);
CALL update_review(2, 3, 3, NULL);  -- rating only
SELECT * FROM get_reviews(2);

-- ---------- REVIEW: expected errors (run one at a time) ----------
CALL create_review(2, 2, 5, 'Never bought this');            -- 42501 not a completed purchase
CALL create_review(2, 5, 4, 'Second review');                 -- 23505 already reviewed
CALL create_review(2, 5, 9, 'Bad rating');                    -- 22023 rating out of range (checked before duplicate)
CALL create_review(2, 3, 4, '   ');                           -- 22023 blank text
CALL create_review(2, 999, 4, 'x');                           -- P0002 product not found
CALL create_review(999, 5, 4, 'x');                           -- P0002 member not found
CALL update_review(3, 1, 1, 'hack'); -- 42501 not owner
CALL update_review(2, 99999, 5, 'x');                         -- P0002 review not found
CALL update_review(2, 1, NULL, '');  -- 22023 nothing to update
CALL delete_review(3, 1);           -- 42501 not owner

-- ---------- COMMENT: success (builds a nested thread on johnsmith's review of product 5) ----------
CALL create_comment(3, 1, 'Does it fit a car cup holder?');          -- top-level by jane
CALL create_comment(2, 1, 'Yes it does!',
                    1);                                       -- author replies to jane
CALL create_comment(4, 1, 'Mine fits too',
                    2);                                         -- depth 2
CALL create_comment(4, 1, 'Agree, great bottle');                   -- second top-level
SELECT * FROM get_comments(p_review_id => 1);
SELECT * FROM get_comments(p_product_id => 5);   -- all threads for the product page in one call

-- ---------- COMMENT: expected errors ----------
CALL create_comment(2, 1, 'Top-level on my own review');  -- 42501
CALL create_comment(2, 1, 'Reply to myself',
                    2);                                  -- 42501
CALL create_comment(4, 2, 'Wrong thread',
                    2);                                  -- 22023 parent on another review
CALL create_comment(4, 99999, 'x');                                                                                -- P0002
CALL create_comment(4, 1, '');                          -- 22023
CALL delete_comment(4, 1);                         -- 42501 not owner
SELECT * FROM get_comments();                                                                                      -- 22023

-- ---------- COMMENT: graceful delete ----------
CALL delete_comment(3, 1);  -- has replies -> SOFT
SELECT * FROM get_comments(p_product_id => 5);                                             -- shows [deleted], replies intact
CALL delete_comment(4, 3);     -- leaf -> HARD
CALL delete_comment(2, 2);      -- leaf -> HARD, also removes the empty [deleted] parent
SELECT * FROM get_comments(p_product_id => 5);

-- ---------- REVIEW delete cascades to comments ----------
CALL delete_review(2, 1);
SELECT COUNT(*) AS orphan_comments FROM comment c LEFT JOIN review r ON r.id = c.review_id WHERE r.id IS NULL;
