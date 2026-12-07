document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  const params = new URLSearchParams(window.location.search);
  const selectedId = params.get("productId") || localStorage.getItem("selectedProductId");
  const selectedName = localStorage.getItem("selectedProductName");

  if (selectedId) {
    document.getElementById("productId").value = selectedId;
  }
  if (selectedName && selectedId) {
    document.getElementById("pageTitle").textContent = `Create Review for ${selectedName}`;
  }

  document.getElementById("createReviewForm").addEventListener("submit", createReview);
});

async function createReview(e) {
  e.preventDefault();
  const token = localStorage.getItem("token");
  const productId = document.getElementById("productId").value.trim();
  const rating = document.getElementById("rating").value;
  const reviewText = document.getElementById("reviewText").value;
  const msgEl = document.getElementById("message");
  const submitBtn = document.getElementById("submitBtn");

  submitBtn.disabled = true;
  submitBtn.textContent = "Creating...";

  try {
    const res = await fetch("/api/review/create", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ productId, rating, reviewText }),
    });

    const data = await res.json();
    if (res.ok && data.success) {
      showMessage(msgEl, `${data.message} (Review ID: ${data.reviewId})`, "success");
      document.getElementById("rating").value = "";
      document.getElementById("reviewText").value = "";
    } else {
      showMessage(msgEl, data.message || "Failed to create review.", "error");
    }
  } catch (err) {
    showMessage(msgEl, "Unable to connect to the server.", "error");
  } finally {
    submitBtn.disabled = false;
    submitBtn.textContent = "Create";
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