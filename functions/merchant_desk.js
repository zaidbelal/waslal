"use strict";
// The Admin SDK is the only writer. No client Firestore grants are needed.
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {FieldValue: F, FieldPath} = require("firebase-admin/firestore");
const day = ms => new Date(ms + 10800000).toISOString().slice(0,10);
const err = (message,code="failed-precondition") => { throw new HttpsError(code,message); };
function valid(ok,msg="بيانات غير صالحة") { if(!ok)err(msg,"invalid-argument"); }
function number(v,min=0,max=1000000000) {
  valid(Number.isSafeInteger(v) && v>=min && v<=max,"قيمة أو كمية خارج النطاق");
  return v;
}
const total = v=> number(v,-Number.MAX_SAFE_INTEGER,Number.MAX_SAFE_INTEGER);
function str(v,n=90,optional=false) {
  valid(typeof v==="string" && (optional||v.trim()) && v.length<=n && !/[\u0000-\u001f]/.test(v));
  return v.trim();
}
function id(v) {valid(v===str(v,128)&&/^[A-Za-z0-9_-]{1,128}$/.test(v));return v;}
const active = p => p && p.is_active===true && p.is_banned!==true && p.role==="merchant";
function rows(q){ return q.docs.map(d=>({...d.data(),id:d.id})); }
function plainItem(i) {
  const {id,name,price,barcode,qty,unit,low} = i;
  return {id,name,price,barcode,qty,unit,low,per:i.per??1,pack:i.pack??""};
}
function keyName(s){return s.toLowerCase().replace(/[أإآ]/g,"ا").replace(/[\u064B-\u065Fـ]/g,"").replace(/\s+/g," ").trim();}
function iso(d){
 valid(/^\d{4}-\d\d-\d\d$/.test(d) && Number.isFinite(Date.parse(d)) && new Date(d).toISOString().startsWith(d));
 return d;
}
const fields = ["cash","credit","expense","cost","sales","count","units"];
function stockAdd(old,qty,cost){
 const after=number(old.qty+qty,0,100000000);
 const value=number(old.value+cost,0,Number.MAX_SAFE_INTEGER);
 return {qty:after,value:after===0?0:value};
}
function removeStock(item,qty){
 if(qty>item.qty)err("الكمية غير كافية • "+item.name);
 const cost=qty===item.qty?item.value:Math.round(item.value/item.qty*qty);
 return {...stockAdd(item,-qty,-cost),cost};
}

module.exports=function shopModule({db,contentId}) {
 const profile=uid=>db.collection("profiles").doc(uid);
 const store=owner=>db.collection("retail_shops").doc(owner);
 const merchants=db.collection("merchant_customers");
 const debt=db.collection("merchant_ledger_entries");
 const summaries=db.collection("merchant_ledger_summaries");
 async function authorize(reader,uid,owner){
   const own=owner===uid;
   const [me,boss,member]=await Promise.all([reader(profile(uid)),
     own?null:reader(profile(owner)),own?null:reader(store(owner).collection("staff").doc(uid))]);
   if(!active(me.data())||(!own&&(!active(boss.data())||!member.exists||member.get("active")!==true))){
     err("تحتاج حساب تاجر نشط وإذنًا من صاحب المتجر","permission-denied");
   }
   return {own,name:own?"صاحب المتجر":member.get("name"),
     credit:own||member.get("credit")===true,order:own||member.get("order")===true};
 }
 async function board(s,uid,roles,a,today) {
   const c=n=>s.collection(n);
   const query=c("items").orderBy(FieldPath.documentId()).limit(251);
   const page=rows(await (a.cursor?query.startAfter(id(a.cursor)):query).get());
   const items=page.slice(0,250);
   const catalog={items:roles.own?items:items.map(plainItem),
     cursor:page.length>250?items.at(-1).id:""};
   if(a.cursor)return catalog;
   const [shift,stats,wants,people,staff,log,system,best,profit]=await Promise.all([
     c("shifts").doc(uid).get(),
     roles.own?c("days").orderBy(FieldPath.documentId()).startAt(day(Date.now()-60*86400000)).endAt(today).get():null,
     c("needs").orderBy("hits","desc").limit(101).get(),
     roles.credit?merchants.where("merchant_id","==",s.id).where("is_deleted","==",false).orderBy("name").limit(151).get():null,
     roles.own?c("staff").limit(101).get():null,
     roles.own?c("ops").orderBy("at","desc").limit(40).get():null,
     roles.own?s.get():null,
     roles.own?c("days").doc(today).collection("sold").orderBy("units","desc").limit(6).get():null,
     roles.own?c("days").doc(today).collection("sold").orderBy("margin","desc").limit(6).get():null
   ]);
   const customers=people?rows(people).slice(0,150).map(v=>({id:v.id,name:v.name,
     ...(roles.own?{balance:Math.round(v.current_balance*100),due:v.due_on||""}:{})})):[];
   return {...catalog,deskVersion:2,roles,today,shift:shift.data()||{},days:stats?rows(stats):[],
     needs:rows(wants).slice(0,100),moreNeeds:wants.size>100,people:customers,morePeople:!!people&&people.size>150,
     staff:staff?rows(staff):[],log:log?rows(log):[],moreLog:!!log&&log.size===40,area:system?.data()?.area||"",
     best:best?rows(best):[],profit:profit?rows(profit):[]};
 }
 async function ledger(tx,owner,uid,ref,customer,amount,items,now,reverse=false,actorName="",cash=0){
   const cr=merchants.doc(id(customer)), sr=summaries.doc(owner);
   const [cc,ss,entry]=await Promise.all([tx.get(cr),tx.get(sr),tx.get(ref)]);
   if(!cc.exists||cc.get("merchant_id")!==owner||cc.get("is_deleted")===true)err("اختر عميلًا نشطًا من دفتر المتجر");
   const c=cc.data(),summary=ss.data()||{};
   const before=total(Math.round(c.current_balance*100));
   const after=total(before+(reverse?-amount:amount));
   if(!reverse && c.credit_limit>0 && after>Math.round(c.credit_limit*100))err("تتجاوز الفاتورة سقف دين العميل");
   if(reverse){
     if(!entry.exists||entry.get("is_voided")||entry.get("merchant_id")!==owner||entry.get("customer_id")!==customer||!entry.get("retail_sale"))err("لا يمكن عكس هذا القيد");
     tx.update(ref,{is_voided:true,voided_at:F.serverTimestamp(),voided_by:uid,void_reason:"إلغاء فاتورة من الكاشير"});
   }else{
     if(entry.exists)err("رقم القيد مستخدم من قبل");
     tx.create(ref,{id:ref.id,merchant_id:owner,customer_id:customer,actor_id:uid,actor_name:actorName,retail_sale:true,
       type:"debt",amount:amount/100,notes:"فاتورة كاشير · "+ref.id.slice(-6)+(cash?" • المدفوع نقدًا "+cash/100+" ر.ي":""),
       retail_cash:cash/100,items:cash?[]:items.map(i=>({name:i.name,quantity:i.qty,product_id:i.id,unit_label:i.unit,
       unit_price:i.price/100,unit_cost:i.cost/i.qty/100,subtotal:i.price*i.qty/100,carton_capacity:1})),
       balance_after:after/100,is_voided:false,created_at:F.serverTimestamp()});
   }
   tx.update(cr,{current_balance:after/100,...(after<=0?{due_on:null}:{}),last_transaction_at:F.serverTimestamp(),
     ledger_version:F.increment(1),updated_at:F.serverTimestamp()});
   const net=total(Math.round((summary.total_market_debt||0)*100)+Math.max(0,after)-Math.max(0,before));
   tx.set(sr,{merchant_id:owner,total_market_debt:Math.max(0,net)/100,
     debtors_count:Math.max(0,(summary.debtors_count||0)+(after>0?1:0)-(before>0?1:0)),
     updated_at:F.serverTimestamp()},{merge:true});
 }
 async function mutate(tx,s,uid,role,a,op,now,today){
   const owner=s.id, c=n=>s.collection(n), kind=a.kind;
   const note={};const own=()=>{if(!role.own)err("هذا الإجراء لصاحب المتجر فقط","permission-denied");};
   let shiftRef=c("shifts").doc(uid);
   const requireShift=async()=>{
     const shift=(await tx.get(shiftRef)).data();
     if(!shift?.open||shift.id!==a.shift)err("افتح وردية مطابقة قبل العملية. راجع صاحب المتجر عند تغيير الوردية.");
     return shift;
   };
   function daily(change){
     const delta={};
     for(const k of fields)if(change[k])delta[k]=F.increment(total(change[k]));
     tx.set(c("days").doc(today),delta,{merge:true});
   }
   switch(kind){
   case "open": {
     if((await tx.get(shiftRef)).data()?.open)err("لديك وردية مفتوحة");
     const opening=number(a.opening);
     tx.set(shiftRef,{id:op.id,open:true,at:now,opening,cash:0,credit:0,expense:0,count:0});
     note.amount=opening; break;
   }
   case "close": {
     const shift=await requireShift(),actual=number(a.actual);
     if(a.count!==shift.count||a.expense!==shift.expense||(a.expected!=null&&a.expected!==shift.opening+shift.cash-shift.expense))err("تغيّرت الوردية. راجع الأرقام مرة أخرى");
     const expected=total(shift.opening+shift.cash-shift.expense);
     Object.assign(note,{amount:actual,expected,difference:actual-expected,shift:shift.id,
       reason:actual===expected?"":str(a.reason||"غير محدد",90)});
     tx.update(shiftRef,{open:false,closedAt:now,actual,expected,difference:actual-expected});break;
   }
   case "expense": {
     const shift=await requireShift(),amount=number(a.amount,1);
     note.amount=amount;note.title=str(a.title);note.shift=shift.id;
     note.category=str(a.category||"أخرى",35);
     tx.update(shiftRef,{expense:F.increment(amount)});daily({expense:amount});break;
   }
   case "item": {
     own();
     const ref=c("items").doc(id(a.item));
     const prev=(await tx.get(ref)).data();
     if(prev&&prev.revision!==a.revision)err("تغيّر المخزون. حدّث القائمة قبل التعديل");
     const barcode=str(a.barcode,48,true);
     if(barcode){
       valid(/^[A-Za-z0-9_.-]+$/.test(barcode));
       const duplicate=await tx.get(c("items").where("barcode","==",barcode).limit(2));
       if(duplicate.docs.some(d=>d.id!==ref.id))err("الباركود مرتبط بصنف آخر");
     }
     const delta=number(a.add,-1000000,1000000);
     const old=prev||{qty:0,value:0};
     const stock=delta<0?removeStock(old,-delta):stockAdd(old,delta,total(number(a.cost)*delta));
     const name=str(a.name,180),unit=str(a.unit,22);
     if(prev&&(prev.qty>0||prev.product)&&unit!==prev.unit)err("لا يمكن تغيير وحدة صنف له رصيد");
     if(delta>0&&a.cost===0)err("سجل تكلفة الشراء أولًا");
     const price=number(a.price,1),low=number(a.low,0,100000),expiry=a.expiry?iso(a.expiry):"";
     const target=number(a.target);
     const per=number(a.per??prev?.per??1,1,100000);
     if(prev?.product&&per!==prev.per)err("سعة عبوة وصال مرتبطة بفاتورة الاستلام");
     tx.set(ref,{name,unit,barcode,price,low,expiry,target,qty:stock.qty,value:stock.value,
       ...(!prev?.product?{per,pack:per>1?"كرتون":""}:{}),
       revision:op.id,updated:now,...(delta>0?{purchase:a.cost}:{}),
       ...(!prev?{created:now}:{} )},{merge:true});
     Object.assign(note,{title:(a.audit?'جرد • ':'')+name,qty:delta,item:ref.id});break;
   }
   case "receive": {
     own();
     const orderId=id(a.order),rec=c("receipts").doc(orderId);
     const [order,snap,old]=await Promise.all([tx.get(db.collection("orders").doc(orderId)),
       tx.get(db.collection("order_items").where("order_id","==",orderId).limit(101)),tx.get(rec)]);
     if(!order.exists||order.get("merchant_id")!==owner||!["delivered","returned"].includes(order.get("status"))||order.get("financial_safe")!==true)err("يلزم طلب مسلّم لهذا المتجر");
     if(snap.empty||snap.size>100)err("تعذّر استلام هذه الفاتورة دفعة واحدة");
     const done=old.data()?.received||{},changes=new Map(),received={};
     for(const d of snap.docs){
       const z=d.data(),per=number(z.unit_qty??z.carton_capacity??1,1,100000);
       const qty=number(z.quantity-(z.returned_quantity||0),0,1000000),delta=qty-(done[d.id]||0);
       received[d.id]=qty;
       if(!delta)continue;
       const product=id(z.product_id),variant=z.variant_id||"",unit=z.unit_label||"كرتون";
       const sku="w_"+contentId([product,variant,unit,per]).slice(0,32);
       const price=number(Math.round(z.price*100),0);
       const m=changes.get(sku)||{name:str(z.product_name,180),product,variant,unit,per,price,qty:0,value:0};
       m.qty+=delta*per;m.value+=price*delta;changes.set(sku,m);
     }
     if(!changes.size)err("هذه الفاتورة مضافة بالفعل ولا توجد مرتجعات جديدة");
     const refs=[...changes.keys()].map(k=>c("items").doc(k));
     const snapshots=await tx.getAll(...refs);
     for(const d of snapshots){
       const z=changes.get(d.id),base=d.data()||{qty:0,value:0};
       if(z.qty+base.qty<0)err("رصيد غير كافٍ لعكس المرتجع • "+z.name);
       const stock=z.qty<0?removeStock(base,-z.qty):stockAdd(base,z.qty,z.value);
       tx.set(d.ref,{...(!d.exists?{created:now,low:z.per,price:0,barcode:"",expiry:"",target:0}:{}),
         name:z.name,unit:"حبة",qty:stock.qty,value:stock.value,product:z.product,variant:z.variant,
         pack:z.unit,per:z.per,purchase:Math.round(z.price/z.per),purchasePack:z.price,
         updated:now,revision:op.id},{merge:true});
     }
     tx.set(rec,{received,at:now});note.title="طلب "+orderId.slice(-6);note.qty=changes.size;break;
   }
   case "partial": {
     own();
     const ref=c("ops").doc(id(a.sale));
     const sale=(await tx.get(ref)).data();
     if(!sale||sale.kind!=="sale"||sale.voided||sale.day!==today||sale.method!=="cash")
       err("راجع فاتورة نقدية مؤكدة من اليوم");
     shiftRef=c("shifts").doc(id(sale.actor));
     const shift=await requireShift();
     if(sale.shift!==shift.id)err("انتهت وردية الفاتورة");
     const line=sale.lines.find(v=>v.id===id(a.item));
     if(!line)err("هذا الصنف غير موجود بالفاتورة");
     const back=number(line.returned||0);
     if(a.previously!==back)err("تغيّر المرتجع. راجع الفاتورة");
     const qty=number(a.qty,1,line.qty-back);
     const item=c("items").doc(line.id),doc=await tx.get(item);
     if(!doc.exists||doc.get("unit")!==line.unit)err("راجع وحدة المخزون");
     const amount=total(line.price*qty);
     // Cumulative rounding guarantees the last return restores the exact cost.
     const cost=Math.round(line.cost*(back+qty)/line.qty)-Math.round(line.cost*back/line.qty);
     const stock=stockAdd(doc.data(),qty,cost);
     line.returned=back+qty;
     const full=sale.lines.every(x=>x.qty===x.returned);
     tx.update(item,{...stock,sold:F.increment(-qty),revision:op.id,updated:now});
     tx.update(ref,{lines:sale.lines,partial:true,fullyReturned:full});
     daily({cash:-amount,sales:-amount,cost:-cost,units:-qty,count:full?-1:0});
     tx.update(shiftRef,{cash:F.increment(-amount),count:F.increment(full?-1:0)});
     tx.set(c("days").doc(today).collection("sold").doc(line.id),
       {name:line.name,units:F.increment(-qty),margin:F.increment(cost-amount)},{merge:true});
     Object.assign(note,{sale:ref.id,amount,shift:shift.id,method:"cash",title:line.name,
         lines:[{id:line.id,name:line.name,unit:line.unit,qty,price:line.price,cost}]});
     break;
   }
   case "split":
   case "sale":
   case "void": {
     const reverse=kind==="void",sign=reverse?-1:1;
     if(reverse)own();
     const previous=reverse?c("ops").doc(id(a.sale)):null;
     const old=previous?(await tx.get(previous)).data():null;
     if(reverse&&(!old||old.kind!=="sale"||old.partial||old.voided||old.day!==today))err("يلزم بيع مؤكد من اليوم ووردية مفتوحة لإلغاء الفاتورة");
     if(reverse)shiftRef=c("shifts").doc(id(old.actor));
     const shift=await requireShift();
     if(reverse&&old.shift!==shift.id)err("انتهت وردية البيع");
     const list=reverse?old.lines:a.lines;
     valid(Array.isArray(list)&&list.length>0&&list.length<=60,"عدد أصناف الفاتورة من 1 إلى 60");
     const byId=new Map(list.map(x=>[id(x.id),x]));
     valid(byId.size===list.length);
     const docs=await tx.getAll(...[...byId.keys()].map(k=>c("items").doc(k)));
     let amount=0,cost=0,units=0;
     const items=docs.map(d=>{
       if(!d.exists)err("الصنف غير موجود");
       const p=d.data(),line=byId.get(d.id);
       const qty=number(line.qty,1,100000),price=number(line.price,1);
       if(!reverse&&price!==p.price)err("تغيّر سعر البيع • "+p.name);
       const used=reverse?line.cost:removeStock(p,qty).cost;
       amount=total(amount+price*qty);cost=total(cost+used);units+=qty;
       return {id:d.id,name:p.name,unit:p.unit,price,qty,cost:used};
     });
     const customer=reverse?old.customer:a.customer||"";
     if(customer&&!role.credit)err("ليست لديك صلاحية البيع الآجل","permission-denied");
     if(kind==="split"&&!customer)err("حدّد العميل قبل تقسيم الدفع");
     const cash=reverse ? number(old.cashPart??(customer?0:amount),0,amount)
       : kind==="split"?number(a.paid,1,amount-1):customer?0:amount;
     const credit=amount-cash;
     const method=credit===0?"cash":cash===0?"credit":"split";
     if(credit>0)await ledger(tx,owner,uid,debt.doc("pos_"+(reverse?previous.id:op.id)),
        customer,credit,items,now,reverse,role.name,cash);
     if(!reverse&&!customer)note.paid=number(a.paid,amount,Number.MAX_SAFE_INTEGER);
     note.cashPart=cash;
     note.creditPart=credit;
     for(let i=0;i<items.length;i++){
       const line=items[i],doc=docs[i];
       const stock=stockAdd(doc.data(),-sign*line.qty,-sign*line.cost);
       tx.update(doc.ref,{...stock,revision:op.id,updated:now,...(!reverse?{lastSale:now}:{}),
         sold:F.increment(sign*line.qty)});
       tx.set(c("days").doc(today).collection("sold").doc(doc.id),{name:line.name,
         units:F.increment(sign*line.qty),margin:F.increment(sign*(line.price*line.qty-line.cost))},{merge:true});
     }
     if(reverse)tx.update(previous,{voided:true});
     daily({cash:cash*sign,credit:credit*sign,sales:amount*sign,cost:cost*sign,count:sign,units:units*sign});
     tx.update(shiftRef,{cash:F.increment(sign*cash),credit:F.increment(sign*credit),count:F.increment(sign)});
     Object.assign(note,{amount,method,customer,shift:shift.id,lines:items,...(reverse?{sale:previous.id}:{})});break;
   }
   case "staff": {
     own();const worker=id(a.worker);
     valid(worker!==uid,"استخدم معرّف العامل وليس حسابك");
     const name=str(a.name,60);
     if(a.active&&!active((await tx.get(profile(worker))).data()))err("يلزم حساب تاجر نشط للعامل");
     const ref=c("staff").doc(worker),prev=await tx.get(ref);
     if(!prev.exists&&!a.active)err("لم يُعثر على العامل");
     tx.set(ref,{name,active:a.active===true,credit:a.credit===true,order:a.order===true,updated:now});
     note.title=name+(a.active?" · تفعيل / تعديل":" · إيقاف");break;
   }
   case "area": {
     own();const area=str(a.area,36,true);
     valid(!area||/^[\u0621-\u064a ]+$/.test(area),"اكتب اسم المديرية بالعربية");
     tx.set(s,{area},{merge:true});note.title=area||"إيقاف المشاركة";break;
   }
   case "need": {
     const title=str(a.title,180),normalized=keyName(title);
     valid(normalized.length>0);
     const ref=c("needs").doc(contentId(normalized));
     const [shop,item]=await Promise.all([tx.get(s),a.item?tx.get(c("items").doc(id(a.item))):null]);
     if(a.item&&(!role.order||!item.exists))err("غير مصرح بطلب التموين","permission-denied");
     const need={name:title,hits:F.increment(1),at:now};
     if(item){need.item=item.id;need.requested=true;}
     tx.set(ref,need,{merge:true});
     const area=shop.data()?.area;
     if(area&&!a.item&&role.own&&!/\d{6}|@|https?:/i.test(title)){
       const district=db.collection("retail_demand").doc(contentId([area,normalized,today.slice(0,7)]));
       tx.set(district,{area,name:normalized,month:today.slice(0,7),hits:F.increment(1),at:now},{merge:true});
     }
     note.title=title;break;
   }
   case "resolve": {
     own();const ref=c("needs").doc(id(a.need)),current=await tx.get(ref);
     if(!current.exists||current.get("hits")!==a.hits)err("تغيّر عدد الطلبات. حدّث القائمة");
     note.title=current.get("name");tx.delete(ref);break;
   }
   case "promise": {
     own();const ref=merchants.doc(id(a.customer)),person=await tx.get(ref);
     if(!person.exists||person.get("merchant_id")!==owner||person.get("is_deleted")||!(person.get("current_balance")>0))err("اختر عميلاً نشطاً عليه دين");
     const due=iso(a.due);valid(due>=today,"اختر اليوم أو موعدًا لاحقًا");
     const v={customer:ref.id,due,amount:number(Math.round(person.get("current_balance")*100),1,Number.MAX_SAFE_INTEGER),at:now};
     if(person.get("retail_promise")){
       tx.update(c("promises").doc(id(person.get("retail_promise"))),{status:"changed",ended:now});
     }
     tx.set(c("promises").doc(op.id),v);
     tx.update(ref,{due_on:due,retail_promise:op.id,updated_at:F.serverTimestamp()});
     note.title=person.get("name");note.customer=ref.id;note.due=due;break;
   }
   default:err("إجراء غير مدعوم","invalid-argument");
   }
   return note;
 }
 const merchantDesk=onCall({region:"us-central1",timeoutSeconds:60},async request=>{
   if(!request.auth)err("سجّل الدخول","unauthenticated");
   const uid=id(request.auth.uid),a=request.data||{},today=day(Date.now());
   if(a.kind==="demand"){
     const p=(await profile(uid).get()).data();
     if(!p||!["admin","super_admin"].includes(p.role)||!p.is_active||p.is_banned)err("للمدير فقط","permission-denied");
     return {list:rows(await db.collection("retail_demand").where("month","==",today.slice(0,7)).limit(501).get())};
   }
   const owner=id(a.owner||uid),s=store(owner);
   if(a.kind==="annual"){
     const role=await authorize(ref=>ref.get(),uid,owner);
     if(!role.own)err("للمالك فقط","permission-denied");
     const end=Number(today.slice(0,4)),year=number(a.year,end-4,end);
     const q=await s.collection("days").orderBy(FieldPath.documentId())
       .startAt(year+"-01-01").endAt(year+"-12-31").limit(366).get();
     const months=Array.from({length:12},(_,i)=>({month:i+1,sales:0,expense:0,cost:0,count:0}));
     for(const doc of q.docs){
       const m=months[Number(doc.id.slice(5,7))-1];
       if(!m)continue;
       for(const k of ["sales","expense","cost","count"])m[k]+=doc.get(k)||0;
     }
     return {year,months};
   }
   if(["board","promises","people","needs","log"].includes(a.kind)){
     const role=await authorize(ref=>ref.get(),uid,owner);
     if(a.kind==="board")return board(s,uid,role,a,today);
     if(a.kind==="needs"){
       let q=s.collection("needs").orderBy("hits","desc");
       if(a.cursor)q=q.startAfter(await s.collection("needs").doc(id(a.cursor)).get());
       return {list:rows(await q.limit(100).get())};
     }
     if(a.kind==="people"&&role.credit){
       let q=merchants.where("merchant_id","==",owner).where("is_deleted","==",false).orderBy("name");
       if(a.cursor){
         const prev=await merchants.doc(id(a.cursor)).get();
         if(!prev.exists||prev.get("merchant_id")!==owner)err("أعد تحميل الدفتر");
         q=q.startAfter(prev);
       }
       return {list:rows(await q.limit(150).get()).map(v=>({id:v.id,name:v.name,
         ...(role.own?{balance:Math.round(v.current_balance*100),due:v.due_on||""}:{})}))};
     }
     if(!role.own)err("لصاحب المتجر فقط","permission-denied");
     if(a.kind==="log"){
       const cursor=await s.collection("ops").doc(id(a.cursor)).get();
       if(!cursor.exists)err("حدّث سجل المتجر");
       return {list:rows(await s.collection("ops").orderBy("at","desc").startAfter(cursor).limit(40).get())};
     }
     const list=rows(await s.collection("promises").where("customer","==",id(a.customer)).limit(501).get());
     return {list:list.sort((a,b)=>b.at-a.at)};
   }
   const op=s.collection("ops").doc(id(a.operationId));
   const digest=contentId(a);
   const result=await db.runTransaction(async tx=>{
     const role=await authorize(ref=>tx.get(ref),uid,owner);
     const prev=await tx.get(op);
     if(prev.exists){
       if(prev.get("actor")!==uid||prev.get("digest")!==digest)err("طلب مكرر ببيانات مختلفة","already-exists");
       return {id:op.id,replayed:true};
     }
     const now=Date.now();
     const note=await mutate(tx,s,uid,role,a,op,now,day(now));
     tx.create(op,{...note,at:now,day:day(now),kind:a.kind==="split"?"sale":a.kind,actor:uid,staff:role.name,digest});
     return {id:op.id,replayed:false};
   });
   // An online sale only refreshes affected items, the till and today's totals.
   // If this optional read fails, the durable operation ID still deduplicates retries.
   if(a.kind!=="sale"||result.replayed||!a.fast||day(Date.now())!==today)return result;
   try{
     const permissions=await authorize(ref=>ref.get(),uid,owner);
     const c=name=>s.collection(name),report=c("days").doc(today);
     const [stock,shift,summary,latest,best,profit,customer]=await Promise.all([
       db.getAll(...a.lines.map(l=>c("items").doc(l.id))),c("shifts").doc(uid).get(),
       permissions.own?report.get():null,permissions.own?op.get():null,
       permissions.own?report.collection("sold").orderBy("units","desc").limit(6).get():null,
       permissions.own?report.collection("sold").orderBy("margin","desc").limit(6).get():null,
       permissions.own&&a.customer?merchants.doc(a.customer).get():null]);
     const items=stock.map(d=>({...d.data(),id:d.id}));
     return {...result,update:{roles:permissions,shift:shift.data(),items:permissions.own?items:items.map(plainItem),
       today,...(permissions.own?{day:{...summary.data(),id:today},entry:{...latest.data(),id:latest.id},
       best:rows(best),profit:rows(profit)}:{}),
       ...(customer?{customer:a.customer,balance:Math.round(customer.get("current_balance")*100)}:{})}};
   }catch(_){return result;}
 });
 // Only vocabulary IDs can cross this boundary. Never proxy user prompts or shop data.
 const vocabulary="ليش ليه لماذا كيف ايش وش اريد اشتي ابغي عايز اعرف ودي افهم اي ماهو ما هي عندي معي في من اكثر اقل احسن اعلي اكبر افضل زاد زادت نزل قلت تراجع تراجعت نزلت ضعيف ضعيفه قليل قليله نقص نقصت قل ارتفع ارتفعت مقارنه قارن امس اليوم الاسبوع اسبوع الشهر شهر اسبوعي شهري البارح قبل السابق الماضي هذا وطيب طيب خلال اخر هذي حاليا لازم اعمل اسوي تنصحني نصيحه اقترح حلل تحليل ملخص خطه حسن ارفع ازيد ازود اقلل اخفض ابيع انظم اتجنب احافظ اوفر احسب كم اجمالي صافي ربح ربحي ارباح ارباحي ربحت ربحنا خساره خسرت اخسر مكسب مكاسبي دخل دخلي هامش راس مال سيوله فلوس مبيعات مبيعاتي بيع بعت بعنا بياعه مصاريف مصاريفي مصروفات تكلفه تكاليف تكاليفي سعر اسعار تسعير سعره خصم عروض جرده مخزون مخزوني مخزن بضاعه بضاعتي منتجات منتج اصناف صنف ناقص ناقصه نواقص خلص بيخلص يخلص نفاد قرب اوشك اوشكت ينفد قربت انتهت صلاحيه صلاحيتها تنتهي ينتهي انتهاء تاريخ راكد راكده بطيء بطيئه تتحرك تمشي ماشيه تنباع ماتباع طلب اطلب اعيد اشتري تموين تموينه توريد اعاده احتاج احتياجات كميه كميات تلف تالف جرد متوفر متبقي باقي متجري متجر بقاله بقالتي محل محلي تجاره زباين زبائن عملاء عميل زبون ديون ديوني دين مديون مديونيه دفتر دفتري عليه عليهم مستحق استحق متاخر متاخره تاخر يسدد سدد سداد تحصيل احصل اجل رصيد حسابات نقد نقدي كاش درج صندوق عجز فرق زياده ورديه ورديتي شفت دوامي كاشير اغلاق اغلق افتح فواتير فاتوره حركه نشاط الاكثر مبيعا ينباع شغال سريع رواجا رواج".split(" ");
 const topics=["profit","stock","slow","expiry","low","debt","shift","best","pricing","general"];
 const key=require("firebase-functions/params").defineSecret("GEMINI_API_KEY");
 const zazaAssist=onCall({region:"us-central1",secrets:[key],timeoutSeconds:30,maxInstances:3},async req=>{
   if(!req.auth)err("سجل الدخول","unauthenticated");
   const uid=id(req.auth.uid),a=req.data||{};
   valid(a.owner===uid && a.version===1 && Array.isArray(a.words) && a.words.length>0 &&
     a.words.length<=40 && a.words.every(n=>Number.isInteger(n)&&n>=0&&n<vocabulary.length));
   const topic=topics.includes(a.previous)?a.previous:"general";
   const rate=store(uid).collection("assistant_limits").doc("usage");
   await db.runTransaction(async tx=>{
     await authorize(r=>tx.get(r),uid,uid);
     const old=(await tx.get(rate)).data()||{},now=Date.now(),today=day(now);
     const used=old.day===today?old.used:0;
     if(used>=30||now-(old.at||0)<5000)err("انتظر أو استخدم الأوامر المحلية","resource-exhausted");
     tx.set(rate,{day:today,at:now,used:used+1});
   });
   const prompt=[
     "You classify Arabic grocery shop questions. Words are filtered and may be incomplete.",
     "First line ONLY one label: profit (sales, costs, profits), stock (inventory valuation), slow (stagnant items), expiry, low (reorder), debt (collections), shift (cash drawer), best (bestsellers), pricing, general.",
     "Second line: one useful short practical Arabic suggestion relevant to this question. No figures, links, questions or claims about actual data. Never claim to have performed an action. No markdown.",
     "Previous subject: "+topic+". Keywords: "+a.words.map(n=>vocabulary[n]).join(" ")
   ].join("\n");
   let response;
   try{
     response=await fetch("https://generativelanguage.googleapis.com/v1beta/models/gemma-4-31b-it:generateContent",{
       method:"POST",redirect:"error",signal:AbortSignal.timeout(16000),
       headers:{"Content-Type":"application/json","x-goog-api-key":key.value()},
       body:JSON.stringify({contents:[{role:"user",parts:[{text:prompt}]}],
         generationConfig:{temperature:0.15,maxOutputTokens:512}})
     });
   }catch{err("اتصال المزود غير متاح","unavailable");}
   if(!response.ok){
     if(response.status===429)err("نفدت حصة المزود مؤقتًا","resource-exhausted");
     if(response.status===404)err("النموذج غير متاح لهذا المشروع","failed-precondition");
     if([400,401,403].includes(response.status))err("راجع مفتاح الخدمة وصلاحية النموذج","failed-precondition");
     err("الخدمة غير متاحة","unavailable");
   }
   const data=await response.json().catch(()=>null);
   const answer=data?.candidates?.[0]?.content?.parts?.filter(p=>!p.thought).map(p=>p.text||"").join("").trim()||"";
   const [label,...lines]=answer.split(/\r?\n/);
   const intent=label.trim().toLowerCase().replace(/[^a-z]/g,"");
   if(!topics.includes(intent))err("تعذّر تفسير الإجابة","unavailable");
   const suggestion=lines.join(" ").trim();
   const tip=/^[ء-يً-ْ ٱ،؛؟.!"«»-]{8,300}$/u.test(suggestion)?suggestion:"";
   return {intent,tip};
 });
 return {merchantDesk,zazaAssist};
};
