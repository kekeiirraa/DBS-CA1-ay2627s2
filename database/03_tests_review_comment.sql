-- =====================================================================
-- Test script for the REVIEW and COMMENT routines
-- Run in pgAdmin Query Tool one block at a time and screenshot the
-- results for the report.
--
-- Members: 2 = johnsmith, 3 = janetaylor, 4 = mikewong
--   johnsmith (2) has COMPLETED orders for products 1, 3, 5, 11, 17
--   janetaylor (3) has COMPLETED orders for products 2, 5, 7, 8, 11
--
-- Starts from empty review/comment tables so the ids below are fixed:
--   review 1 = johnsmith / product 5
--   review 2 = janetaylor / product 5
--   review 3 = johnsmith / product 1
-- =====================================================================
TRUNCATE public.comment, public.review RESTART IDENTITY;


-- ---------- REVIEW: success ----------
CALL create_review(2, 5, 5, 'Awesome bottle, keeps water cold all day', NULL);
CALL create_review(3, 5, 1, 'Poor - lid leaked', NULL);
CALL create_review(2, 1, 4, 'Solid everyday bottle', NULL);
SELECT * FROM get_reviews(2);

CALL update_review(2, 3, 3, NULL);                    -- rating only
CALL update_review(2, 3, NULL, 'Good, but a bit heavy'); -- text only
SELECT * FROM get_reviews(2);


-- ---------- REVIEW: expected errors (run one at a time) ----------
CALL create_review(2, 2, 5, 'Never bought this', NULL);   -- not from a completed order
CALL create_review(2, 5, 4, 'Second review', NULL);       -- already reviewed
CALL create_review(2, 3, 9, 'Bad rating', NULL);          -- rating out of range
CALL create_review(2, 3, 4, '   ', NULL);                 -- blank text
CALL create_review(2, 999, 4, 'x', NULL);                 -- product not found
CALL create_review(999, 5, 4, 'x', NULL);                 -- member not found
CALL update_review(3, 1, 1, 'Changing someone else''s review'); -- not the owner
CALL update_review(2, 99999, 5, 'x');                     -- review not found
CALL update_review(2, 1, NULL, '');                       -- nothing to update
CALL delete_review(3, 1, NULL);                           -- not the owner
SELECT * FROM get_reviews(999);                           -- member not found


-- ---------- COMMENT: success (nested thread on johnsmith's review 1) ----------
CALL create_comment(3, 1, 'Does it fit a car cup holder?', NULL, NULL); -- comment 1: top-level by jane
CALL create_comment(2, 1, 'Yes it does!', 1, NULL);                     -- comment 2: author replies to jane
CALL create_comment(4, 1, 'Mine fits too', 2, NULL);                    -- comment 3: reply to a reply
CALL create_comment(4, 1, 'Agree, great bottle', NULL, NULL);           -- comment 4: second top-level
SELECT * FROM get_comments(1, NULL);   -- comments of one review
SELECT * FROM get_comments(NULL, 5);   -- comments of every review of product 5


-- ---------- COMMENT: expected errors (run one at a time) ----------
CALL create_comment(2, 1, 'Top-level on my own review', NULL, NULL); -- author cannot post top-level
CALL create_comment(2, 1, 'Reply to myself', 2, NULL);               -- author replying to own comment
CALL create_comment(4, 2, 'Wrong thread', 2, NULL);                  -- parent is on another review
CALL create_comment(4, 99999, 'x', NULL, NULL);                      -- review not found
CALL create_comment(4, 1, '', NULL, NULL);                           -- empty comment
CALL delete_comment(4, 1, NULL);                                     -- not the owner
SELECT * FROM get_comments(NULL, NULL);                              -- no id given


-- ---------- COMMENT: graceful delete ----------
CALL delete_comment(3, 1, NULL);       -- has replies -> SOFT
SELECT * FROM get_comments(NULL, 5);   -- shows [deleted], replies still there
CALL create_comment(4, 1, 'Reply to deleted', 1, NULL); -- error: cannot reply to a deleted comment
CALL delete_comment(4, 3, NULL);       -- leaf -> HARD
CALL delete_comment(2, 2, NULL);       -- leaf -> HARD, and the empty [deleted] parent is removed too
SELECT * FROM get_comments(NULL, 5);


-- ---------- REVIEW delete removes its comments (ON DELETE CASCADE) ----------
CALL delete_review(2, 1, NULL);
SELECT COUNT(*) AS comments_left_on_review_1
FROM public.comment
WHERE review_id = 1;
SELECT COUNT(*) AS orphan_comments
FROM public.comment
WHERE review_id NOT IN (SELECT id FROM public.review);
