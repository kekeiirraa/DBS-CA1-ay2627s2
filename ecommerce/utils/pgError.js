const PG_STATUS_MAP = {
  "22023": 400, // invalid_parameter_value
  "22P02": 400, // invalid_text_representation
  "23514": 400, // check_violation
  "P0001": 400, // raise_exception (default)
  "42501": 403, // insufficient_privilege
  "P0002": 404, // no_data_found
  "23505": 409, // unique_violation
};

const handlePgError = (res, err) => {
  const status = PG_STATUS_MAP[err.code];
  if (status) {
    return res.status(status).json({ success: false, message: err.message });
  }
  console.error(err);
  return res.status(500).json({ success: false, message: "Server error." });
};

module.exports = { handlePgError };
