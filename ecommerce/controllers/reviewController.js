const reviewModel = require("../models/reviewModel");
const { handlePgError } = require("../utils/pgError");

const parseIntOrNull = (val) => {
  if (val === undefined || val === null || val === "") return null;
  const parsed = Number(val);
  return Number.isInteger(parsed) ? parsed : NaN;
};

const createReview = async (req, res) => {
  try {
    const memberId = req.user.id;
    const productId = parseIntOrNull(req.body.productId);
    const rating = parseIntOrNull(req.body.rating);
    const reviewText = req.body.reviewText ?? null;

    if (Number.isNaN(productId)) {
      return res.status(400).json({ success: false, message: "Product ID must be a valid integer." });
    }
    if (Number.isNaN(rating)) {
      return res.status(400).json({ success: false, message: "Rating must be a whole number from 1 to 5." });
    }

    const row = await reviewModel.createReview(memberId, productId, rating, reviewText);
    res.status(201).json({
      success: true,
      message: "Review created successfully.",
      reviewId: row ? row.pReviewId : null,
    });
  } catch (err) {
    handlePgError(res, err);
  }
};

const getReviews = async (req, res) => {
  try {
    const memberId = req.user.id;
    const reviews = await reviewModel.getReviewsByMember(memberId);
    res.json({ success: true, reviews });
  } catch (err) {
    handlePgError(res, err);
  }
};

const updateReview = async (req, res) => {
  try {
    const memberId = req.user.id;
    const reviewId = parseIntOrNull(req.params.id ?? req.body.reviewId);
    const rating = parseIntOrNull(req.body.rating);
    const reviewText =
      req.body.reviewText !== undefined && req.body.reviewText !== ""
        ? req.body.reviewText
        : null;

    if (Number.isNaN(reviewId)) {
      return res.status(400).json({ success: false, message: "Review ID must be a valid integer." });
    }
    if (Number.isNaN(rating)) {
      return res.status(400).json({ success: false, message: "Rating must be a whole number from 1 to 5." });
    }

    await reviewModel.updateReview(memberId, reviewId, rating, reviewText);
    res.json({ success: true, message: "Review updated successfully." });
  } catch (err) {
    handlePgError(res, err);
  }
};

const deleteReview = async (req, res) => {
  try {
    const memberId = req.user.id;
    const reviewId = parseIntOrNull(req.params.id ?? req.body.reviewId);

    if (Number.isNaN(reviewId)) {
      return res.status(400).json({ success: false, message: "Review ID must be a valid integer." });
    }

    const row = await reviewModel.deleteReview(memberId, reviewId);
    const commentsDeleted = row ? row.pCommentsDeleted : 0;
    res.json({
      success: true,
      message: `Review deleted successfully (${commentsDeleted} comment${Number(commentsDeleted) === 1 ? "" : "s"} removed).`,
      commentsDeleted,
    });
  } catch (err) {
    handlePgError(res, err);
  }
};

module.exports = {
  createReview,
  getReviews,
  updateReview,
  deleteReview,
};
