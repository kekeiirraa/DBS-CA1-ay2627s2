const { query } = require("../config/database");

const getSaleOrderSummary = async ({
  startDate = null,
  endDate = null,
  gender = null,
  productType = null,
  status = null,
  ageGroup = null,
  groupBy = "none",
  sortBy = "order_date",
  sortDir = "DESC",
}) => {
  const result = await query(
    "SELECT * FROM public.get_sale_order_summary($1, $2, $3, $4, $5, $6, $7, $8, $9)",
    [
      startDate || null,
      endDate || null,
      gender || null,
      productType || null,
      status || null,
      ageGroup || null,
      groupBy || "none",
      sortBy || "order_date",
      sortDir || "DESC",
    ]
  );
  return result.rows;
};

module.exports = { getSaleOrderSummary };
