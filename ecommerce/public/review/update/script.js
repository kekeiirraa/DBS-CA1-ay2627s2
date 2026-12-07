document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  const params = new URLSearchParams(window.location.search);
  const reviewId = params.get("id") || localStorage.getItem("selectedReviewId");
  const rating = localStorage.getItem("selectedReviewRating");
  const text = localStorage.getItem("selectedReviewText");

  if (reviewId) document.getElementById("reviewId").value = reviewId;

  // Only prefill if the saved values belong to this review
  if (reviewId && reviewId === localStorage.getItem("selectedReviewId")) {
    if (rating) document.getElementById("rating").value = rating;
    if (text) document.getElementById("reviewText").value = text;
  }

  document.getElementById("updateReviewForm").addEventListener("submit", updateReview);
});

async function updateReview(e) {
  e.preventDefault();
  const token = localStorage.getItem("token");
  const reviewId = document.getElementById("reviewId").value.trim();
  const rating = document.getElementById("rating").value;
  const reviewText = document.getElementById("reviewText").value;
  const msgEl = document.getElementById("message");
  const submitBtn = document.getElementById("submitBtn");

  submitBtn.disabled = true;
  submitBtn.textContent = "Updating...";

  try {
    const res = await fetch("/api/review/update", {
      method: "PUT",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        reviewId,
        rating: rating || null,
        reviewText: reviewText || null,
      }),
    });

    const data = await res.json();
    if (res.ok && data.success) {
      showMessage(msgEl, data.message, "success");
    } else {
      showMessage(msgEl, data.message || "Failed to update review.", "error");
    }
  } catch (err) {
    showMessage(msgEl, "Unable to connect to the server.", "error");
  } finally {
    submitBtn.disabled = false;
    submitBtn.textContent = "Update";
  }
}

function showMessage(el, msg, type) {
  el.textContent = msg;
  el.className = `message ${type}`;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}