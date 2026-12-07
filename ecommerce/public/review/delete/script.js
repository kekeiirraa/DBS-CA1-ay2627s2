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
  if (reviewId) {
    document.getElementById("reviewId").value = reviewId;
  }

  document.getElementById("deleteReviewForm").addEventListener("submit", deleteReview);
});

async function deleteReview(e) {
  e.preventDefault();
  const token = localStorage.getItem("token");
  const reviewId = document.getElementById("reviewId").value.trim();
  const msgEl = document.getElementById("message");
  const submitBtn = document.getElementById("submitBtn");

  submitBtn.disabled = true;
  submitBtn.textContent = "Deleting...";

  try {
    const res = await fetch("/api/review/delete", {
      method: "DELETE",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ reviewId }),
    });

    const data = await res.json();
    if (res.ok && data.success) {
      showMessage(msgEl, data.message, "success");
    } else {
      showMessage(msgEl, data.message || "Failed to delete review.", "error");
    }
  } catch (err) {
    showMessage(msgEl, "Unable to connect to the server.", "error");
  } finally {
    submitBtn.disabled = false;
    submitBtn.textContent = "Delete";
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