let myReviews = [];

document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;
  loadMyReviews();
});

async function loadMyReviews() {
  const token = localStorage.getItem("token");
  const msgEl = document.getElementById("message");
  const listEl = document.getElementById("reviewList");

  try {
    const res = await fetch("/api/review/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();

    if (!res.ok || !data.success) {
      showMessage(msgEl, data.message || "Failed to load reviews.", "error");
      listEl.innerHTML = "";
      return;
    }

    const reviews = data.reviews || [];
    myReviews = reviews;
    if (reviews.length === 0) {
      listEl.innerHTML = `
        <div class="empty-state">
          <h3>No reviews yet</h3>
          <p>You have not written any product reviews yet.</p>
          <div style="margin-top: 14px;">
            <a href="/review/create" class="btn btn-primary btn-sm">Write a Review</a>
          </div>
        </div>`;
      return;
    }

    listEl.innerHTML = reviews.map((r) => `
      <div class="review-card">
        <div class="review-header">
          <div>
            <div class="review-id">Review ID: ${r.reviewId}</div>
            <div class="review-product">Product Name: ${escapeHtml(r.productName)}</div>
          </div>
          <div class="review-stars" title="${r.rating} / 5">${renderStars(r.rating)}</div>
        </div>
        <div class="review-text">Review Text: ${escapeHtml(r.reviewText)}</div>
        <div class="review-meta">
          <span>Last Updated: ${formatDateTime(r.updatedAt)}</span>
          <span>Comments: ${r.commentCount ?? 0}</span>
        </div>
        <div class="review-actions">
          <button class="btn btn-primary btn-sm" onclick="goToUpdate(${r.reviewId})">Update</button>
          <button class="btn btn-danger btn-sm" onclick="goToDelete(${r.reviewId})">Delete</button>
          <a href="/product/retrieve?id=${r.productId}" class="btn btn-secondary btn-sm">View Product</a>
        </div>
      </div>
    `).join("");
  } catch (err) {
    showMessage(msgEl, "Unable to connect to the server.", "error");
  }
}

function goToUpdate(reviewId) {
  const review = myReviews.find((r) => r.reviewId === reviewId);
  localStorage.setItem("selectedReviewId", reviewId);
  localStorage.setItem("selectedReviewRating", review ? review.rating : "");
  localStorage.setItem("selectedReviewText", review ? review.reviewText : "");
  window.location.href = `/review/update?id=${reviewId}`;
}

function goToDelete(reviewId) {
  localStorage.setItem("selectedReviewId", reviewId);
  window.location.href = `/review/delete?id=${reviewId}`;
}

function renderStars(rating) {
  const n = Math.max(0, Math.min(5, Number(rating) || 0));
  return "★".repeat(n) + "☆".repeat(5 - n);
}

function formatDateTime(ts) {
  if (!ts) return "N/A";
  return new Date(ts).toLocaleString("en-SG");
}

function escapeHtml(str) {
  return String(str ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function showMessage(el, msg, type) {
  el.textContent = msg;
  el.className = `message ${type}`;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
