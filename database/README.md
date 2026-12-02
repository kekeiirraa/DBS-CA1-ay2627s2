# Database layer: Reviews, Comments, Admin Dashboard

Run these files in pgAdmin's Query Tool, in this order, against the restored `ecommerce` database:

| File | Purpose |
|---|---|
| `01_review_comment_tables.sql` | Creates the `review` and `comment` tables (re-runnable) |
| `02_review_comment_routines.sql` | `create_review`, `update_review`, `delete_review`, `get_reviews`, `create_comment`, `get_comments`, `delete_comment` |
| `03_tests_review_comment.sql` | Success and error test cases (screenshot these for the report) |
| `04_sale_order_summary.sql` | `get_sale_order_summary` for the admin dashboard |
| `05_tests_sale_order_summary.sql` | Dashboard test cases |

At submission time, export `functions_&_stored_procedures.sql` from pgAdmin as the brief describes (Backup → Plain → Only schemas).

---

## 1. New entities (put these in the Lucidchart ERD)

**review**: `id` PK · `member_id` FK→member · `product_id` FK→product · `rating` SMALLINT 1–5 · `review_text` VARCHAR(1000) · `created_at` · `updated_at`
- UNIQUE (`member_id`, `product_id`)
- Relationships: member 1 ── 0..* review; product 1 ── 0..* review

**comment**: `id` PK · `review_id` FK→review (ON DELETE CASCADE) · `member_id` FK→member · `parent_comment_id` self-FK (NULL = top-level) · `comment_text` VARCHAR(500) · `is_deleted` · `created_at` · `deleted_at`
- Composite FK (`parent_comment_id`, `review_id`) → comment(`id`, `review_id`)
- Relationships: review 1 ── 0..* comment; member 1 ── 0..* comment; comment 0..1 ── 0..* comment (replies, recursive)

## 2. Design decisions and assumptions (be ready to explain each in the interview)

1. **One review per member per product.** A member can buy the same product in many orders, but one product gets one opinion from them, which they edit as it changes (Amazon/Shopee work the same way). This prevents spam and keeps average ratings fair. It is enforced by a UNIQUE constraint, so it holds even if two requests arrive at the same moment.
2. **Eligibility uses `EXISTS`, not a JOIN.** A member may have bought the product in several COMPLETED orders. `EXISTS` stops at the first match and returns no duplicate rows.
3. **`review` has no link to `sale_order_item`.** The review describes the product, not one order. Linking it to a single order line would make the purchase history the owner of the review.
4. **`created_at` and `updated_at` are separate columns.** The UI shows "Last Updated", and keeping the original post time costs only one column.
5. **Comments use an adjacency list** (`parent_comment_id` pointing back to the same table), which allows unlimited nesting. The tree is read with a **recursive CTE**. Each row carries `depth` for indentation and `sort_path` (an array of ancestor ids) for depth-first display order.
6. **The composite FK `(parent_comment_id, review_id)`** guarantees in the schema itself that a reply belongs to the same review as its parent. A plain self-FK would allow a reply on review A to point to a comment on review B.
7. **Graceful delete.** A comment with replies is soft-deleted: its text is wiped and it shows as `[deleted]`, so other members' replies are not lost. A comment with no replies is hard-deleted, and any `[deleted]` ancestors left with no replies are removed too. A CHECK constraint keeps `is_deleted`, `comment_text` and `deleted_at` consistent.
8. **Review deletion removes the whole thread.** `delete_review` deletes the comments explicitly (and returns how many), and `ON DELETE CASCADE` is a second safeguard.
9. **Access rules are enforced in the database:**
   - Only the author can update or delete their review or comment.
   - The review author cannot post a top-level comment on their own review.
   - The review author can reply only to *other* members' comments.
   - Nobody can reply to a deleted comment.
10. **Indexes** on `review(product_id)`, `comment(review_id)`, `comment(parent_comment_id)` and `comment(member_id)` cover the lookups the app runs. `get_comments(p_product_id => …)` loads every thread on a product page in one query instead of one query per review (no N+1).
11. **Text is trimmed and length-limited** in the procedures, and the table CHECK constraints apply the same rules again, so bad data cannot get in even through direct SQL.

## 3. Error convention (the backend maps these to HTTP status codes)

| SQLSTATE | Meaning | HTTP |
|---|---|---|
| `22023` | invalid input | 400 |
| `42501` | not allowed (ownership or business rule) | 403 |
| `P0002` | not found | 404 |
| `23505` | duplicate review | 409 |

In Node, `err.code` holds the SQLSTATE and `err.message` holds the user-friendly text, so the controller can do:

```js
const STATUS = { "22023": 400, "42501": 403, "P0002": 404, "23505": 409 };
res.status(STATUS[err.code] || 500).json({ success: false, message: STATUS[err.code] ? err.message : "Server error." });
```

Calling from the model (procedures return their INOUT values as a row):

```js
await query("CALL create_review($1, $2, $3, $4, NULL)", [memberId, productId, rating, text]);
await query("SELECT * FROM get_reviews($1)", [memberId]);
```

## 4. `get_sale_order_summary`

All filters are optional and can be combined. Grouping and sorting use whitelisted values and static SQL (no dynamic `EXECUTE`), so the function cannot be hit by SQL injection.

- Filters: `p_start_date`, `p_end_date` (inclusive), `p_gender`, `p_product_type`, `p_status`, `p_age_group`
- `p_group_by`: `none` | `product` | `product_type` | `customer` | `gender` | `age_group` | `month` | `status`
- `p_sort_by`: `order_date` | `total_amount` | `quantity` | `order_count` | `customer_name` | `label` | `status`
- `p_sort_dir`: `ASC` | `DESC`

In detail mode, every row also carries the KPI totals (orders, customers, revenue, average order value), so the stat cards come from the database, as the brief requires. Test 1 reproduces the brief's sample exactly: 2 orders, S$156.30 revenue, S$78.15 average order value.

Assumption: age group uses the member's **current** age. Buckets are Under 25, 25-34, 35-44, 45 and above.
