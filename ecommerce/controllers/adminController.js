const adminModel = require("../models/adminModel");
const { handlePgError } = require("../utils/pgError");

const getSaleOrderSummary = async (req, res) => {
  try {
    const {
      startDate,
      endDate,
      gender,
      productType,
      status,
      ageGroup,
      groupBy,
      sortBy,
      sortDir,
    } = req.query;

    const rows = await adminModel.getSaleOrderSummary({
      startDate,
      endDate,
      gender,
      productType,
      status,
      ageGroup,
      groupBy,
      sortBy,
      sortDir,
    });

    res.json({ success: true, rows });
  } catch (err) {
    handlePgError(res, err);
  }
};

module.exports = { getSaleOrderSummary };
