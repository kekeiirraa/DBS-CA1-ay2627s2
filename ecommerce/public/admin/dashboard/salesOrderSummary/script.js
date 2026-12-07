document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  const role = localStorage.getItem("role");

  if (!token || parseInt(role, 10) !== 1) {
    window.location.href = "/auth/login";
    return;
  }

  const username = localStorage.getItem("username") || "Admin";
  document.getElementById("navUsername").textContent = username;

  // Load all orders when the page opens; the admin can then filter
  loadSummary();
});

async function loadSummary() {
  const token = localStorage.getItem("token");
  const msgEl = document.getElementById("message");
  msgEl.className = "message hidden";

  const params = new URLSearchParams();
  const startDate = document.getElementById("startDate").value;
  const endDate = document.getElementById("endDate").value;
  const productType = document.getElementById("productCategory").value;
  const gender = document.getElementById("genderFilter").value;
  const ageGroup = document.getElementById("ageGroupFilter").value;
  const status = document.getElementById("statusFilter").value;
  const groupBy = document.getElementById("groupBy").value || "none";
  const sortBy = document.getElementById("sortBy").value || "order_date";
  const sortDir = document.getElementById("sortDir").value || "DESC";

  if (startDate) params.set("startDate", startDate);
  if (endDate) params.set("endDate", endDate);
  if (productType) params.set("productType", productType);
  if (gender) params.set("gender", gender);
  if (ageGroup) params.set("ageGroup", ageGroup);
  if (status) params.set("status", status);
  params.set("groupBy", groupBy);
  params.set("sortBy", sortBy);
  params.set("sortDir", sortDir);

  try {
    const res = await fetch(`/api/admin/dashboard/salesOrderSummary?${params.toString()}`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();

    if (!res.ok || !data.success) {
      showMessage(msgEl, data.message || "Failed to load sales order summary.", "error");
      clearTable();
      return;
    }

    const rows = data.rows || [];
    renderTable(rows, groupBy);
    updateStatCards(rows);
  } catch (err) {
    showMessage(msgEl, "Unable to connect to the server.", "error");
  }
}

function renderTable(rows, groupBy = "none") {
  const thead = document.getElementById("summaryTableHead");
  const tbody = document.getElementById("summaryTableBody");
  const countEl = document.getElementById("resultCount");

  const isGrouped = groupBy !== "none";
  if (isGrouped) {
    thead.innerHTML = `
      <tr>
        <th>Group</th>
        <th>Orders</th>
        <th>Customers</th>
        <th>Total Qty</th>
        <th>Total Revenue</th>
        <th>Avg Order Value</th>
        <th>Revenue Share</th>
        <th>Latest Order</th>
      </tr>`;
  } else {
    thead.innerHTML = `
      <tr>
        <th>Order ID</th>
        <th>Order Date</th>
        <th>Customer Name</th>
        <th>Gender</th>
        <th>Product Name</th>
        <th>Category</th>
        <th>Qty</th>
        <th>Unit Price</th>
        <th>Total Amount</th>
        <th>Status</th>
      </tr>`;
  }

  countEl.textContent = `${rows.length} record${rows.length === 1 ? "" : "s"} found`;

  if (rows.length === 0) {
    const colSpan = isGrouped ? 8 : 10;
    tbody.innerHTML = `
      <tr>
        <td colspan="${colSpan}" class="table-placeholder">
          <div class="placeholder-content">
            <div class="placeholder-icon">🔍</div>
            <p>No matching records found for the selected filters.</p>
          </div>
        </td>
      </tr>`;
    return;
  }

  if (isGrouped) {
    tbody.innerHTML = rows.map((r) => `
      <tr>
        <td><strong>${escapeHtml(r.groupLabel)}</strong></td>
        <td>${r.orderCount ?? 0}</td>
        <td>${r.customerCount ?? 0}</td>
        <td>${r.totalQuantity ?? 0}</td>
        <td>S$${formatMoney(r.totalRevenue)}</td>
        <td>S$${formatMoney(r.avgOrderValue)}</td>
        <td>${Number(r.revenueSharePct || 0).toFixed(2)}%</td>
        <td>${formatDisplayDate(r.orderDatetime)}</td>
      </tr>
    `).join("");
    return;
  }

  tbody.innerHTML = rows.map((r) => {
    const genderLabel = r.gender === "M" ? "Male" : r.gender === "F" ? "Female" : escapeHtml(r.gender);
    return `
      <tr>
        <td>#${r.orderId}</td>
        <td>${formatDisplayDate(r.orderDatetime)}</td>
        <td>${escapeHtml(r.customerName)}</td>
        <td>${genderLabel}</td>
        <td>${escapeHtml(r.productName)}</td>
        <td>${escapeHtml(r.productType)}</td>
        <td>${r.quantity}</td>
        <td>S$${formatMoney(r.unitPrice)}</td>
        <td>S$${formatMoney(r.totalAmount)}</td>
        <td>${escapeHtml(r.status)}</td>
      </tr>
    `;
  }).join("");
}

function updateStatCards(rows) {
  const ordersEl = document.getElementById("statTotalOrders");
  const revenueEl = document.getElementById("statTotalRevenue");
  const customersEl = document.getElementById("statTotalCustomers");
  const avgEl = document.getElementById("statAvgOrder");

  if (!rows || rows.length === 0) {
    ordersEl.textContent = "0";
    revenueEl.textContent = "S$0.00";
    customersEl.textContent = "0";
    avgEl.textContent = "S$0.00";
    return;
  }

  // Overall totals are calculated by get_sale_order_summary and are the same on every row
  const first = rows[0];
  ordersEl.textContent = first.overallOrders ?? 0;
  revenueEl.textContent = `S$${formatMoney(first.overallRevenue)}`;
  customersEl.textContent = first.overallCustomers ?? 0;
  avgEl.textContent = `S$${formatMoney(first.overallAvgOrder)}`;
}

function clearTable() {
  const thead = document.getElementById("summaryTableHead");
  const tbody = document.getElementById("summaryTableBody");
  const countEl = document.getElementById("resultCount");
  countEl.textContent = "No data loaded";
  thead.innerHTML = `
    <tr>
      <th>Order ID</th>
      <th>Order Date</th>
      <th>Customer Name</th>
      <th>Gender</th>
      <th>Product Name</th>
      <th>Category</th>
      <th>Qty</th>
      <th>Unit Price</th>
      <th>Total Amount</th>
      <th>Status</th>
    </tr>`;
  tbody.innerHTML = `
    <tr>
      <td colspan="10" class="table-placeholder">
        <div class="placeholder-content">
          <div class="placeholder-icon">📊</div>
          <p>Use the filters above and click <strong>Search</strong> to load data.</p>
        </div>
      </td>
    </tr>`;

  ["statTotalOrders", "statTotalRevenue", "statTotalCustomers", "statAvgOrder"]
    .forEach((id) => {
      document.getElementById(id).textContent = "–";
    });
}

function resetFilters() {
  document.getElementById("startDate").value = "";
  document.getElementById("endDate").value = "";
  document.getElementById("productCategory").value = "";
  document.getElementById("genderFilter").value = "";
  document.getElementById("ageGroupFilter").value = "";
  document.getElementById("statusFilter").value = "";
  document.getElementById("groupBy").value = "none";
  document.getElementById("sortBy").value = "order_date";
  document.getElementById("sortDir").value = "DESC";

  clearTable();
  document.getElementById("message").className = "message hidden";
}

function exportCSV() {
  const table = document.getElementById("summaryTable");
  const rows = Array.from(table.querySelectorAll("tr"));
  const hasPlaceholder = rows.some((r) => r.querySelector(".table-placeholder"));
  if (hasPlaceholder || rows.length <= 1) {
    const msgEl = document.getElementById("message");
    showMessage(msgEl, "No data to export. Click Search first.", "error");
    return;
  }

  const csvContent = rows
    .map((row) =>
      Array.from(row.querySelectorAll("th, td"))
        .map((cell) => {
          const text = cell.textContent.trim().replace(/"/g, '""');
          return `"${text}"`;
        })
        .join(",")
    )
    .join("\n");

  const blob = new Blob([csvContent], { type: "text/csv;charset=utf-8;" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = "sales_order_summary.csv";
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(url);
}

function formatMoney(val) {
  return Number(val || 0).toFixed(2);
}

function formatDisplayDate(ts) {
  if (!ts) return "N/A";
  return new Date(ts).toLocaleDateString("en-GB", {
    day: "2-digit",
    month: "short",
    year: "numeric",
  });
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