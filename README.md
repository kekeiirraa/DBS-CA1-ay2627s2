# HydroMax Shop – DBS CA1

Online shopping web application built with Node.js, Express, and PostgreSQL for **DBS CA1**.

## Setup & Installation

### 1. Database Setup

1. Create a PostgreSQL database named `ecommerce`, then run `ecommerce/CreateDbTable.sql` followed by `ecommerce/SeedData.sql` (or restore the database backup).
2. In pgAdmin Query Tool (connected to `ecommerce`), run the SQL scripts in `database/` in order:
   1. `database/01_review_comment_tables.sql` – creates the `review` and `comment` tables and constraints.
   2. `database/02_review_comment_routines.sql` – creates the stored procedures and functions for reviews and comments (`create_review`, `update_review`, `delete_review`, `get_reviews`, `create_comment`, `get_comments`, `get_comment_depth`, `delete_comment`).
   3. `database/04_sale_order_summary.sql` – creates `get_age_group` and `get_sale_order_summary` for the admin dashboard.
   4. _(Optional)_ Run `database/03_tests_review_comment.sql` and `database/05_tests_sale_order_summary.sql` in pgAdmin to check all routines (re-run `01` first so `03` starts from empty tables).

### 2. Application Setup

1. Navigate to the `ecommerce/` folder:
   ```bash
   cd ecommerce
   ```
2. Install dependencies:
   ```bash
   npm install
   ```
3. Configure `.env` inside `ecommerce/`:
   ```env
   DB_HOST=localhost
   DB_PORT=5432
   DB_USER=postgres
   DB_PASSWORD=your_password
   DB_NAME=ecommerce
   JWT_SECRET=your_jwt_secret
   JWT_EXPIRES_IN=1d
   PORT=3000
   ```
4. Start the server:
   ```bash
   npm start
   ```
5. Open `http://localhost:3000` in your browser.

### Test accounts

All seeded accounts use the password `password`.

| Username     | Role  | Notes                                         |
| ------------ | ----- | --------------------------------------------- |
| `admin`      | ADMIN | Redirected to the admin dashboard             |
| `johnsmith`  | USER  | Completed orders for products 1, 3, 5, 11, 17 |
| `janetaylor` | USER  | Completed orders for products 2, 5, 7, 8, 11  |
| `mikewong`   | USER  |                                               |

## Database routines

The design, constraints and assumptions are documented in [`database/README.md`](database/README.md).
`functions_&_stored_procedures.sql` is the schema-only export of the final database from pgAdmin.

## Implemented Features

- **Review Management**:
  - `/review/create` – create a review for a product from a completed order (`POST /api/review/create`)
  - `/review/retrieve/all` – view all reviews written by the logged-in member (`GET /api/review/retrieve/all`)
  - `/review/update` – update rating and/or review text (`PUT /api/review/update`)
  - `/review/delete` – delete a review and its associated comments (`DELETE /api/review/delete`)
- **Comment Management**:
  - `/product/retrieve?id=<productId>` – view product details, reviews, and nested comment threads (`GET /api/product/retrieve/:id`, `GET /api/comment/retrieve`)
  - Post top-level comments and nested replies (`POST /api/comment/create`), with soft-delete for comments that have replies and hard-delete for leaf comments (`DELETE /api/comment/delete`)
- **Admin Dashboard**:
  - `/admin/dashboard/salesOrderSummary` – filter, group, sort, view KPI stat cards, and export CSV using `get_sale_order_summary` (`GET /api/admin/dashboard/salesOrderSummary`, protected by `verifyToken` and `verifyAdmin`)
