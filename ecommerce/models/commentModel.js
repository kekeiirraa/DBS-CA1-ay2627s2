const { query } = require("../config/database");

const createComment = async (memberId, reviewId, commentText, parentCommentId = null) => {
  const result = await query(
    "CALL public.create_comment($1, $2, $3, $4, NULL)",
    [memberId, reviewId, commentText, parentCommentId]
  );
  return result.rows[0];
};

const getComments = async ({ reviewId = null, productId = null }) => {
  const result = await query(
    "SELECT * FROM public.get_comments($1, $2)",
    [reviewId, productId]
  );
  return result.rows;
};

const deleteComment = async (memberId, commentId) => {
  const result = await query(
    "CALL public.delete_comment($1, $2, NULL)",
    [memberId, commentId]
  );
  return result.rows[0];
};

module.exports = {
  createComment,
  getComments,
  deleteComment,
};
