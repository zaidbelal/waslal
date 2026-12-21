"use strict";

// Reporting and shift counts are isolated from the mutation paths for orders and money.
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { FieldValue, Timestamp } = require("firebase-admin/firestore");
const options = { region: "us-central1", timeoutSeconds: 60 };
const managers = ["admin", "super_admin"];
const finance = [...managers, "accountant"];
const offset = 3 * 3600000, day = 86400000;
const dateOf = ms => new Date(ms + offset).toISOString().slice(0, 10);
const midnight = ms => Date.parse(dateOf(ms)) - offset;
const money = cents => cents / 100;

function cents(value) {
  const n = Math.round(value * 100);
  if (!Number.isFinite(value) || !Number.isSafeInteger(n)) {
    throw new HttpsError("failed-precondition", "تعذرت قراءة أحد المبالغ. راجع بيانات السجلات.");
  }
  return n;
}
function counted(value) {
  if (!Number.isFinite(value) || value < 0 || value >= 1e12 ||
      Math.abs(value * 100 - Math.round(value * 100)) > 0.0001) {
    throw new HttpsError("invalid-argument", "اكتب القيمة الفعلية بمنزلتين عشريتين كحد أقصى");
  }
  return cents(value);
}
const fee = o => cents(o.delivery_fee > 0 ? o.delivery_fee : 500);
async function rows(tx, query, max = 4000) {
  const snapshot = await tx.get(query.limit(max + 1));
  if (snapshot.size > max) {
    throw new HttpsError("resource-exhausted", "تجاوزت البيانات حجم التقرير. اختر فترة أقصر أو راجع الإدارة.");
  }
  return snapshot.docs;
}
async function inventory(db, tx, orders) {
  const sold = new Map();
  let size = 0;
  for (let i = 0; i < orders.length; i += 30) {
    const batch = orders.slice(i, i + 30);
    const items = await rows(tx, db.collection("order_items")
      .where("order_id", "in", batch.map(o => o.id))
      .select("order_id","product_id","product_name","quantity","returned_quantity","price"));
    const seen = new Map();
    size += items.length;
    if (size > 15000) throw new HttpsError("resource-exhausted", "اختر فترة أقصر لحركة المخزون");
    for (const doc of items) {
      const item = doc.data();
      seen.set(item.order_id, (seen.get(item.order_id) || 0) + 1);
      const qty = item.quantity - (item.returned_quantity ?? 0);
      if (!item.product_id || !Number.isSafeInteger(qty) || qty < 0 || !Number.isFinite(item.price)) {
        throw new HttpsError("failed-precondition", "راجع كميات وأسعار الفواتير");
      }
      if (!qty) continue;
      const entry = sold.get(item.product_id) || {name:item.product_name || "صنف", sales:0, ids:new Set()};
      entry.ids.add(item.order_id);
      entry.sales += cents(item.price * qty);
      sold.set(item.product_id, entry);
    }
    if (batch.some(o => !seen.has(o.id) || (o.get("items_count") != null && seen.get(o.id) !== o.get("items_count")))) {
      throw new HttpsError("failed-precondition", "بعض الفواتير تفتقد أصنافًا. تعذّر تحديد حركة المخزون بدقة.");
    }
  }
  const idle = [], empty = [];
  let unknown = 0;
  const catalog = await rows(tx, db.collection("products").select("name","stock","is_deleted","is_active"));
  for (const doc of catalog) {
    const p = doc.data();
    if (p.is_deleted || p.is_active === false) continue;
    const name = p.name || "صنف";
    if (sold.has(doc.id)) sold.get(doc.id).name = name;
    if (!Number.isFinite(p.stock) || p.stock < 0) { unknown++; continue; }
    if (p.stock === 0) empty.push({name,stock:0});
    else if (!sold.has(doc.id)) idle.push({name,stock:p.stock});
  }
  idle.sort((a,b) => b.stock - a.stock);
  const best = [...sold.values()].sort((a,b) => b.sales - a.sales).slice(0,15)
    .map(e => ({name:e.name,sales:money(e.sales),orders:e.ids.size}));
  return {best, unknown, idleCount:idle.length, emptyCount:empty.length,
    idle:idle.slice(0,50), empty:empty.slice(0,50)};
}

async function report(db, tx, days, stock) {
  const start = midnight(Date.now()) - (days - 1) * day;
  const period = (name,key) => db.collection(name).where(key, ">=", Timestamp.fromMillis(start))
    .where(key, "<", Timestamp.fromMillis(start + days * day));
  const trend = Array.from({length:days}, (_,i) => ({
    date:dateOf(start + i * day), sales:0, expenses:0, gross:0, delivery:0, orders:0, missing:0,
  }));
  const byTime = t => trend[Math.floor((t.toMillis() - start) / day)];
  const all = await rows(tx, period("orders","delivered_at")
    .select("total_amount","total","status","delivered_at","payment_method","driver_id",
      "delivery_fee","total_profit","items_count","returned_amount","profit_recorded"));
  const orders = all
    .filter(o => ["delivered","return_requested"].includes(o.get("status")));
  const meta = {from:trend[0].date,to:trend[days-1].date,orders:orders.length};
  if (stock) return {...meta,...await inventory(db, tx, orders)};
  let cash=0, credit=0, other=0, underReview=0;
  let returns = all.filter(doc => doc.get("status") === "returned")
    .reduce((sum,doc) => sum + cents(doc.get("returned_amount") ?? 0), 0);
  for (let i = 0; i < orders.length; i += 100) {
    const batch = orders.slice(i, i+100);
    const profits = await tx.getAll(...batch.map(o => db.collection("order_financials").doc(o.id)));
    for (const [j,doc] of batch.entries()) {
      const o = doc.data(), row = byTime(o.delivered_at);
      const value = cents(o.total_amount ?? o.total);
      row.orders++;
      row.sales += value;
      if (o.status === "return_requested") underReview++;
      returns += cents(o.returned_amount ?? 0);
      if (o.payment_method === "cash") cash += value;
      else if (["credit","deferred"].includes(o.payment_method)) credit += value;
      else other += value;
      const gross = profits[j].data()?.total_profit ?? o.total_profit;
      if (!Number.isFinite(gross) || o.profit_recorded === false || profits[j].data()?.profit_cost_complete === false) row.missing++;
      else row.gross += cents(gross);
      if (o.driver_id) row.delivery += fee(o);
    }
  }
  const groups = new Map();
  const expensesDocs = await rows(tx, period("treasury_expenses","created_at")
    .select("amount","entry_type","category","created_at"));
  for (const doc of expensesDocs) {
    const e = doc.data();
    if (e.entry_type !== "expense") continue;
    const value = cents(e.amount), category = String(e.category || "other");
    byTime(e.created_at).expenses += value;
    groups.set(category,(groups.get(category) || 0) + value);
  }
  const sum = k => trend.reduce((a,b) => a+b[k],0);
  const missing = sum("missing"), gross = sum("gross"), expenses = sum("expenses"), delivery = sum("delivery");
  return {...meta,cash:money(cash),credit:money(credit),other:money(other),returns:money(returns),underReview,
    sales:money(sum("sales")),gross:missing ? null : money(gross),missing,expenses:money(expenses),
    delivery:money(delivery),result:missing ? null : money(gross - expenses - delivery),
    categories:[...groups].sort((a,b) => b[1]-a[1]).map(([name,v]) => ({name,amount:money(v)})),
    trend:trend.map(r => ({date:r.date,orders:r.orders,sales:money(r.sales),expenses:money(r.expenses),
      result:r.missing ? null : money(r.gross - r.expenses - r.delivery)}))};
}

module.exports = function operations({db, requireActiveRole, contentId}) {
  async function actor(request, roles) {
    const uid = request.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "سجّل الدخول");
    const {data} = await requireActiveRole(uid,roles,"لا يملك هذا الحساب صلاحية الإجراء");
    return {uid,name:String(data.full_name || data.name || "المحاسب").slice(0,120)};
  }

  const businessPulse = onCall(options, async request => {
    const stock = request.data?.stock === true, days = request.data?.days;
    await actor(request, stock ? managers : finance);
    if (![1,7,30].includes(days)) throw new HttpsError("invalid-argument", "اختر مدة التقرير");
    return db.runTransaction(tx => report(db,tx,days,stock),{readOnly:true});
  });

  // Count the drawer and bank independently. Never post a balancing transaction.
  const treasuryCount = onCall(options, async request => {
    const {uid,name} = await actor(request,finance);
    const input = request.data || {};
    const vault = db.collection("accounting_treasury").doc("main");
    const closings = db.collection("treasury_closings");
    return db.runTransaction(async tx => {
      const snap = await tx.get(vault);
      const d = snap.data() || {};
      const date = dateOf(snap.readTime.toMillis());
      const cash = cents(d.cash_vault_balance ?? 0), bank = cents(d.bank_balance ?? 0);
      const revision = contentId([date,snap.updateTime?.seconds ?? 0,snap.updateTime?.nanoseconds ?? 0,cash,bank]);
      if (input.action === "read") {
        const recent = await tx.get(closings.orderBy("created_at","desc").limit(15));
        const history = recent.docs.map(row => {
          const {created_at,by,...record} = row.data();
          return {...record,at:created_at.toMillis()};
        });
        return {date,revision,cash:money(cash),bank:money(bank),history,closed:history.some(r => r.revision === revision)};
      }
      if (input.action !== "close" || typeof input.revision !== "string" || !/^[a-f0-9]{64}$/.test(input.revision))
        throw new HttpsError("invalid-argument","حدّث الجرد");
      const actualCash = counted(input.cash), actualBank = counted(input.bank);
      const reason = String(input.reason || "").trim();
      const ref = closings.doc(input.revision);
      const old = await tx.get(ref);
      if (old.exists) {
        const record = old.data();
        if (record.by === uid && record.countedCash === money(actualCash) &&
            record.countedBank === money(actualBank) && record.reason === reason) return {success:true,repeat:true};
        throw new HttpsError("already-exists","سبق إقفال هذه الوردية. حدّث السجل.");
      }
      if (revision !== input.revision)
        throw new HttpsError("failed-precondition","تغير رصيد الخزينة أو بدأ يوم جديد. حدّث الجرد أولًا.");
      if ((cash !== actualCash || bank !== actualBank) && reason.length < 3)
        throw new HttpsError("invalid-argument","اكتب سبب فرق الجرد");
      if (reason.length > 240) throw new HttpsError("invalid-argument","اختصر الملاحظة إلى 240 حرفًا");
      tx.create(ref,{revision,date,by:uid,name,reason,cash:money(cash),bank:money(bank),
        countedCash:money(actualCash),countedBank:money(actualBank),cashDiff:money(actualCash - cash),
        bankDiff:money(actualBank - bank),created_at:FieldValue.serverTimestamp()});
      return {success:true,repeat:false};
    });
  });

  const driverShift = onCall(options, async request => {
    const {uid} = await actor(request,["driver"]);
    return db.runTransaction(async tx => {
      const start = midnight(Date.now());
      const q = db.collection("orders").where("driver_id","==",uid)
        .where("financial_safe","==",true).where("status","==","delivered");
      // Historical orders may omit cash_settled until settlement.
      const pending = await rows(tx,q.select("order_number","invoice_number","delivered_at","store_name",
        "merchant_name","cash_settled","delivery_fee","total_amount","total","payment_method"),10000);
      let fees=0, cash=0, unpaid=0, openFees=0, today=0;
      const outstanding=[];
      for (const d of pending) {
        const o = d.data(), when = o.delivered_at?.toMillis?.();
        const isCash = (o.payment_method || "cash") === "cash";
        const value = cents(o.total_amount ?? o.total);
        if (when >= start && when < start + day) {
          today++;
          fees += fee(o);
          if (isCash) cash += value;
        }
        if (o.cash_settled === true || !isCash) continue;
        unpaid += value;
        openFees += fee(o);
        outstanding.push({number:String(o.order_number ?? o.invoice_number ?? d.id.slice(0,7)),
          store:String(o.store_name || o.merchant_name || "متجر"),value:money(value),
          date:when ? dateOf(when) : "غير مؤرخ"});
      }
      outstanding.sort((a,b) => a.date.localeCompare(b.date));
      return {date:dateOf(start),earnings:money(fees),today,cash:money(cash),unpaid:money(unpaid),
        fees:money(openFees),count:outstanding.length,orders:outstanding.slice(0,100)};
    },{readOnly:true});
  });
  return {businessPulse,treasuryCount,driverShift};
};
