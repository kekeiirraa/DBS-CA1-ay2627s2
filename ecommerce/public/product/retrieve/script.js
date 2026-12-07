let allProducts = [];
let currentProductId = null;

document.addEventListener("DOMContentLoaded", () => {
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }

  const params = new URLSearchParams(window.location.search);
  const productId = params.get("id");

  if (productId) {
    currentProductId = productId;
    document.getElementById("allProductsSection").classList.add("hidden");
    document.getElementById("singleProductSection").classList.remove("hidden");
    document.getElementById("pageTitle").textContent = "Retrieve Single Product";
    document.getElementById("pageSubtitle").textContent = "Product details, customer reviews, and comment threads";
    loadSingleProduct(productId);
  } else {
    loadProducts();
  }
});

async function loadProducts() {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/product/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();
    if (data.success) {
      allProducts = data.products;
      renderProducts(allProducts);
    } else {
      showMessage(data.message, "error");
    }
  } catch (err) {
    showMessage("Failed to load products. Please try again.", "error");
  }
}

function renderProducts(products) {
  const grid = document.getElementById("productGrid");
  const countEl = document.getElementById("productCount");

  countEl.textContent = `Showing ${products.length} product${products.length !== 1 ? "s" : ""}`;

  if (products.length === 0) {
    grid.innerHTML = `
      <div class="no-results">
        <div class="no-results-icon">🔍</div>
        <h3>No products found</h3>
        <p>Try adjusting your search or filter.</p>
      </div>`;
    return;
  }

  grid.innerHTML = products.map((p) => {
    const stockClass = p.stockQuantity === 0 ? "out" : p.stockQuantity < 20 ? "low" : "";
    const stockLabel = p.stockQuantity === 0 ? "Out of Stock" : `${p.stockQuantity} in stock`;
    return `
      <div class="product-card">
        <div class="product-image-wrapper">
          <div class="product-image-placeholder">🍶</div>
          <span class="product-type-badge">${escapeHtml(p.productType || "Bottle")}</span>
        </div>
        <div class="product-body">
          <div class="product-name">${escapeHtml(p.name)}</div>
          <div class="product-description">${escapeHtml(p.description || "No description available.")}</div>
          <div class="product-country">🌏 Made in ${escapeHtml(p.country || "N/A")}</div>
          <div class="product-meta">
            <span class="product-price">S$${parseFloat(p.unitPrice).toFixed(2)}</span>
            <span class="product-stock ${stockClass}">${stockLabel}</span>
          </div>
          <div class="card-actions">
            <button class="btn-secondary-outline" onclick="viewSingleProduct(${p.id})">
              💬 View Reviews &amp; Comments
            </button>
            <button class="btn-review" onclick="goToReview(${p.id}, '${encodeURIComponent(p.name)}')">
              ✍️ Write a Review
            </button>
          </div>
        </div>
      </div>`;
  }).join("");
}

function viewSingleProduct(productId) {
  window.location.href = `/product/retrieve?id=${productId}`;
}

async function loadSingleProduct(productId) {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch(`/api/product/retrieve/${productId}`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();
    if (!res.ok || !data.success) {
      showMessage(data.message || "Failed to load product.", "error");
      return;
    }

    renderSingleProduct(data.product);
    renderProductReviews(data.reviews || [], data.comments || []);
  } catch (err) {
    showMessage("Failed to load product details.", "error");
  }
}

function renderSingleProduct(p) {
  const container = document.getElementById("singleProductContainer");
  container.innerHTML = `
    <div class="single-product-card">
      <table class="single-product-table">
        <thead>
          <tr>
            <th>Name</th>
            <th>Description</th>
            <th>Unit Price</th>
            <th>Country</th>
            <th>Product Type</th>
            <th>Stock</th>
            <th>Manufactured On</th>
            <th>Action</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td><strong>${escapeHtml(p.name)}</strong></td>
            <td>${escapeHtml(p.description || "N/A")}</td>
            <td>S$${parseFloat(p.unitPrice).toFixed(2)}</td>
            <td>${escapeHtml(p.country || "N/A")}</td>
            <td>${escapeHtml(p.productType || "N/A")}</td>
            <td>${p.stockQuantity}</td>
            <td>${formatDateTime(p.manufacturedOn)}</td>
            <td>
              <button class="btn-comment" onclick="goToReview(${p.id}, '${encodeURIComponent(p.name)}')">
                Write Review
              </button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>`;
}

function renderProductReviews(reviews, comments) {
  const container = document.getElementById("productReviewsContainer");
  const currentMemberId = parseInt(localStorage.getItem("memberId"), 10);

  if (reviews.length === 0) {
    container.innerHTML = `
      <div class="product-review-card">
        <p style="color:#64748b;">No reviews for this product yet.</p>
      </div>`;
    return;
  }

  const commentsByReview = {};
  comments.forEach((c) => {
    if (!commentsByReview[c.reviewId]) commentsByReview[c.reviewId] = [];
    commentsByReview[c.reviewId].push(c);
  });

  const orderCommentsTree = (list) => {
    const byParent = {};
    list.forEach((c) => {
      const key = c.parentCommentId || "root";
      if (!byParent[key]) byParent[key] = [];
      byParent[key].push(c);
    });
    const ordered = [];
    const walk = (parentKey) => {
      (byParent[parentKey] || []).forEach((item) => {
        ordered.push(item);
        walk(item.commentId);
      });
    };
    walk("root");
    return ordered;
  };

  container.innerHTML = reviews.map((r) => {
    const reviewComments = orderCommentsTree(commentsByReview[r.id] || []);
    const commentsHtml = reviewComments.length === 0
      ? `<p style="color:#64748b;font-size:0.88rem;">No comments yet. Be the first to comment!</p>`
      : reviewComments.map((c) => renderCommentItem(c, r.id, currentMemberId)).join("");

    return `
      <div class="product-review-card">
        <div class="review-top">
          <div class="review-author">Member Username: ${escapeHtml(r.memberUsername)}</div>
          <div class="review-stars" title="${r.rating} / 5">${renderStars(r.rating)}</div>
        </div>
        <div class="review-body">Review Text: ${escapeHtml(r.reviewText)}</div>
        <div class="review-updated">Last Updated: ${formatDateTime(r.updatedAt)}</div>

        <div class="comments-box">
          <div class="comments-title">Comments (${reviewComments.filter((c) => !c.isDeleted).length})</div>
          <form class="comment-form" onsubmit="handleCreateComment(event, ${r.id}, null)">
            <input type="text" id="comment-input-${r.id}" class="comment-input" maxlength="500" placeholder="Add a comment on this review..." required />
            <button type="submit" class="btn-comment">Post Comment</button>
          </form>
          <div class="comment-thread">
            ${commentsHtml}
          </div>
        </div>
      </div>`;
  }).join("");
}

function renderCommentItem(c, reviewId, currentMemberId) {
  const indentPx = Math.min(Number(c.depth) || 0, 6) * 24;
  if (c.isDeleted) {
    return `
      <div class="comment-item deleted" style="margin-left: ${indentPx}px;">
        <div class="comment-text">[deleted]</div>
      </div>`;
  }

  const isOwner = Number(c.memberId) === currentMemberId;
  const authorTag = c.isReviewAuthor ? `<span class="author-badge">Review Author</span>` : "";

  return `
    <div class="comment-item" style="margin-left: ${indentPx}px;">
      <div class="comment-meta">
        <span class="comment-username">${escapeHtml(c.memberUsername)}</span>
        ${authorTag}
        <span>${formatDateTime(c.createdAt)}</span>
      </div>
      <div class="comment-text">${escapeHtml(c.commentText)}</div>
      <div class="comment-actions">
        <button type="button" class="btn-link btn-reply" onclick="toggleReplyForm(${c.commentId})">Reply</button>
        ${isOwner ? `<button type="button" class="btn-link btn-del-comment" onclick="deleteComment(${c.commentId})">Delete</button>` : ""}
      </div>
      <form id="reply-form-${c.commentId}" class="reply-form hidden" onsubmit="handleCreateComment(event, ${reviewId}, ${c.commentId})">
        <input type="text" id="reply-input-${c.commentId}" class="comment-input" maxlength="500" placeholder="Write a reply..." required />
        <button type="submit" class="btn-comment">Reply</button>
      </form>
    </div>`;
}

function toggleReplyForm(commentId) {
  const form = document.getElementById(`reply-form-${commentId}`);
  if (form) {
    form.classList.toggle("hidden");
    if (!form.classList.contains("hidden")) {
      const input = document.getElementById(`reply-input-${commentId}`);
      if (input) input.focus();
    }
  }
}

function handleCreateComment(event, reviewId, parentCommentId) {
  event.preventDefault();
  createComment(reviewId, parentCommentId);
}

async function createComment(reviewId, parentCommentId = null) {
  const token = localStorage.getItem("token");
  const inputId = parentCommentId ? `reply-input-${parentCommentId}` : `comment-input-${reviewId}`;
  const inputEl = document.getElementById(inputId);
  const commentText = inputEl ? inputEl.value : "";

  try {
    const res = await fetch("/api/comment/create", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ reviewId, commentText, parentCommentId }),
    });

    const data = await res.json();
    if (res.ok && data.success) {
      showMessage(data.message, "success");
      await loadSingleProduct(currentProductId);
    } else {
      showMessage(data.message || "Failed to post comment.", "error");
    }
  } catch (err) {
    showMessage("Unable to connect to the server.", "error");
  }
}

async function deleteComment(commentId) {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/comment/delete", {
      method: "DELETE",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ commentId }),
    });

    const data = await res.json();
    if (res.ok && data.success) {
      showMessage(data.message, "success");
      await loadSingleProduct(currentProductId);
    } else {
      showMessage(data.message || "Failed to delete comment.", "error");
    }
  } catch (err) {
    showMessage("Unable to connect to the server.", "error");
  }
}

function filterProducts() {
  const search = document.getElementById("searchInput").value.toLowerCase();
  const category = document.getElementById("categoryFilter").value;
  const sort = document.getElementById("sortFilter").value;

  let filtered = allProducts.filter((p) => {
    const matchSearch =
      p.name.toLowerCase().includes(search) ||
      (p.description && p.description.toLowerCase().includes(search));
    const matchCategory = !category || p.productType === category;
    return matchSearch && matchCategory;
  });

  if (sort === "price-asc") filtered.sort((a, b) => a.unitPrice - b.unitPrice);
  else if (sort === "price-desc") filtered.sort((a, b) => b.unitPrice - a.unitPrice);
  else if (sort === "name-asc") filtered.sort((a, b) => a.name.localeCompare(b.name));

  renderProducts(filtered);
}

function goToReview(productId, productName) {
  localStorage.setItem("selectedProductId", productId);
  localStorage.setItem("selectedProductName", decodeURIComponent(productName));
  window.location.href = `/review/create?productId=${productId}`;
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

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}

function showMessage(msg, type = "error") {
  const el = document.getElementById("message");
  el.textContent = msg;
  el.className = `message ${type}`;
  window.scrollTo({ top: 0, behavior: "smooth" });
}