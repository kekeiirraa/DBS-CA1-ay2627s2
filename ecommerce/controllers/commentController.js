const commentModel = require("../models/commentModel");
const { handlePgError } = require("../utils/pgError");

const parseIntOrNull = (val) => {
  if (val === undefined || val === null || val === "") return null;
  const parsed = Number(val);
  return Number.isInteger(parsed) ? parsed : NaN;
};

const createComment = async (req, res) => {
  try {
    const memberId = req.user.id;
    const reviewId = parseIntOrNull(req.body.reviewId);
    const parentCommentId = parseIntOrNull(req.body.parentCommentId);
    const commentText = req.body.commentText ?? null;

    if (Number.isNaN(reviewId)) {
      return res.status(400).json({ success: false, message: "Review ID must be a valid integer." });
    }
    if (Number.isNaN(parentCommentId)) {
      return res.status(400).json({ success: false, message: "Parent comment ID must be a valid integer." });
    }

    const row = await commentModel.createComment(memberId, reviewId, commentText, parentCommentId);
    res.status(201).json({
      success: true,
      message: parentCommentId ? "Reply posted successfully." : "Comment posted successfully.",
      commentId: row ? row.pCommentId : null,
    });
  } catch (err) {
    handlePgError(res, err);
  }
};

const getComments = async (req, res) => {
  try {
    const reviewId = parseIntOrNull(req.query.reviewId);
    const productId = parseIntOrNull(req.query.productId);

    if (Number.isNaN(reviewId) || Number.isNaN(productId)) {
      return res.status(400).json({ success: false, message: "Invalid review or product ID." });
    }

    const comments = await commentModel.getComments({ reviewId, productId });
    res.json({ success: true, comments });
  } catch (err) {
    handlePgError(res, err);
  }
};

const deleteComment = async (req, res) => {
  try {
    const memberId = req.user.id;
    const commentId = parseIntOrNull(req.params.id ?? req.body.commentId);

    if (Number.isNaN(commentId)) {
      return res.status(400).json({ success: false, message: "Comment ID must be a valid integer." });
    }

    const row = await commentModel.deleteComment(memberId, commentId);
    const mode = row ? row.pMode : "HARD";
    const message =
      mode === "SOFT"
        ? "Comment deleted (kept as [deleted] because it has replies)."
        : "Comment deleted successfully.";

    res.json({ success: true, message, mode });
  } catch (err) {
    handlePgError(res, err);
  }
};

module.exports = {
  createComment,
  getComments,
  deleteComment,
};
