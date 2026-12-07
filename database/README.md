# Database layer: Reviews, Comments, Admin Dashboard

Run these files in pgAdmin's Query Tool, in this order, against the restored `ecommerce` database:

| File | Purpose |
|---|---|
| `01_review_comment_tables.sql` | Creates the `review` and `comment` tables (re-runnable) |
| `02_review_comment_routines.sql` | `create_review`, `update_review`, `delete_review`, `get_reviews`, `create_comment`, `get_comments`, `get_comment_depth`, `delete_comment` |
| `03_tests_review_comment.sql` | Success and error test cases for reviews and comments |
| `04_sale_order_summary.sql` | `get_age_group` and `get_sale_order_summary` for the admin dashboard |
| `05_tests_sale_order_summary.sql` | Test cases for the dashboard function |

`functions_&_stored_procedures.sql` in the repository root is the pgAdmin export (Backup -> Plain -> Only schemas) of the final database.

## 1. New entities

**review**

| Column | Type | Constraints |
|---|---|---|
| `id` | SERIAL | PK |
| `member_id` | INTEGER | NOT NULL, FK -> `member(id)` |
| `product_id` | INTEGER | NOT NULL, FK -> `product(id)` |
| `rating` | INTEGER | NOT NULL, CHECK 1 to 5 |
| `review_text` | VARCHAR(1000) | NOT NULL, CHECK not blank |
| `created_at` | TIMESTAMP | NOT NULL, DEFAULT CURRENT_TIMESTAMP |
| `updated_at` | TIMESTAMP | NOT NULL, DEFAULT CURRENT_TIMESTAMP |

`UNIQUE (member_id, product_id)`

**comment**

| Column | Type | Constraints |
|---|---|---|
| `id` | SERIAL | PK |
| `review_id` | INTEGER | NOT NULL, FK -> `review(id)` ON DELETE CASCADE |
| `member_id` | INTEGER | NOT NULL, FK -> `member(id)` |
| `parent_comment_id` | INTEGER | NULL, FK -> `comment(id)` ON DELETE CASCADE (NULL = top-level comment) |
| `comment_text` | VARCHAR(500) | NOT NULL |
| `is_deleted` | BOOLEAN | NOT NULL, DEFAULT FALSE |
| `created_at` | TIMESTAMP | NOT NULL, DEFAULT CURRENT_TIMESTAMP |
| `deleted_at` | TIMESTAMP | NULL |

Relationships: a member writes many reviews; a product has many reviews; a review has many comments; a member writes many comments; a comment has many replies (self-referencing 1:M).

## 2. Design decisions and assumptions

1. **One review per member per product.** A member can buy the same product in several orders, so `UNIQUE (member_id, product_id)` keeps one review per product. The member updates it instead of posting duplicates.
2. **Review only after a completed order.** `create_review` checks that the member has a `sale_order` with status `COMPLETED` containing the product. Orders that are `PACKING` or `CANCELLED` do not count.
3. **No `sale_order_id` in `review`.** The review is about the product, not a particular order, so storing the order would add a dependency that is not needed (and would break the one-review-per-product rule).
4. **Separate `created_at` and `updated_at`.** Keeps the original post time while showing "Last Updated" on the page.
5. **Self-referencing `parent_comment_id`.** Supports replies to replies at any depth with a single `comment` table. `get_comment_depth` uses a `WHILE` loop to work out how deeply a comment is nested, and the page indents it by that depth.
6. **Top-level comments and the review author.** Other members can post top-level comments. The review author cannot post a top-level comment on their own review, but can reply to comments from other members. Assumption: the author also cannot reply to their own comment, since that would work like a top-level comment.
7. **Graceful delete.** A comment that has replies is soft-deleted (`is_deleted = TRUE`, text set to `'[deleted]'`, author hidden) so the replies under it still make sense. A comment with no replies is hard-deleted, and any `[deleted]` parents left with no replies are removed in a loop. Nobody can reply to a deleted comment.
8. **Cascade delete on reviews.** `ON DELETE CASCADE` on `comment.review_id` means deleting a review deletes all its comments.
9. **Validation in the database.** Every rule (input, ownership, purchase, reply rules) is checked with `IF ... RAISE EXCEPTION` inside the stored procedures and functions, so the rules work the same from the app and from pgAdmin. The app shows the exception message to the user.

## 3. Admin dashboard: `get_sale_order_summary`

Joins `sale_order`, `member`, `sale_order_item` and `product`.

| Feature | Parameters |
|---|---|
| Filtering | start date, end date, gender, product type, order status, age group (`NULL` = no filter) |
| Grouping and aggregation | `none` (order-line detail), `product`, `product_type`, `customer`, `gender`, `age_group`, `month`, `status`. Each group returns `COUNT` of orders and customers, `SUM` of quantity and revenue, average order value and % of revenue |
| Sorting | `order_date`, `total_amount`, `quantity`, `order_count`, `customer_name`, `label`, `status`, ascending or descending |

All of these can be combined, e.g. completed orders from female customers aged 25-34, grouped by product, sorted by revenue. Every row also carries the overall totals for the filtered data, which the stat cards show. Group, sort and filter values are checked against fixed lists, and invalid values raise an error.
