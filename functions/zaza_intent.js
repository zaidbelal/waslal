"use strict";

// Off by default. Only forward the single user-reviewed shopping phrase.
// Do not attach account information, catalog data, voice or ledger records.
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {defineSecret} = require("firebase-functions/params");
const key = defineSecret("ZAZA_API_KEY");
const item = {
  type:"object",additionalProperties:false,required:["name","quantity","unit"],
  properties:{
    name:{type:"string"},quantity:{type:"integer"},
    unit:{type:"string",enum:["كرتون","حبة","علبة",""]}
  }
};
const schema = {type:"object",additionalProperties:false,required:["items"],
  properties:{items:{type:"array",items:item}}};
module.exports = db => onCall({region:"us-central1",timeoutSeconds:15,
    secrets:[key],maxInstances:3}, async request=>{
  const uid=request.auth?.uid;
  if(!uid)throw new HttpsError("unauthenticated","سجّل الدخول");
  if(process.env.ZAZA_OPENAI_ENABLED!=="true" || request.data?.consent!=="openai-cart-once-v1"){
    throw new HttpsError("failed-precondition","الفهم السحابي غير متاح أو لم تتم الموافقة على إرسال العبارة");
  }
  const input=request.data?.text;
  if(typeof input!=="string"||!input.trim()||input.length>200||
    /(?:عميل|زبون|رصيد|تحصيل|دفتر|كلمة مرور|حساب|عنوان|ريال|هاتف|جوال|دين|ديون|رمز|مفتاح)/u.test(input)||
    /[\u0000-\u001f@]|(?:[0-9٠-٩۰-۹][ -]?){6}|https?:/i.test(input))return {items:[]};
  const profile=db.collection("profiles").doc(uid);
  const usage=db.collection("retail_shops").doc(uid).collection("usage").doc("zaza");
  const today=new Date(Date.now()+10800000).toISOString().slice(0,10);
  await db.runTransaction(async tx=>{
    const [person,previous]=await Promise.all([tx.get(profile),tx.get(usage)]);
    const p=person.data();
    if(!p||p.role!=="merchant"||!p.is_active||p.is_banned)
      throw new HttpsError("permission-denied","حساب تاجر نشط مطلوب");
    const count=previous.get("day")===today?previous.get("count")||0:0;
    if(count>=25)throw new HttpsError("resource-exhausted","استخدم المساعد المحلي");
    tx.set(usage,{day:today,count:count+1});
  });
  try{
    const result=await fetch("https://api.openai.com/v1/responses",{
      method:"POST",headers:{"content-type":"application/json",authorization:"Bearer "+key.value()},
      signal:AbortSignal.timeout(8500),
      body:JSON.stringify({model:"gpt-4.1-mini",store:false,max_output_tokens:480,
        instructions:"Parse only affirmative Arabic/Yemeni requests to add named grocery products to the Wissal shopping cart. Copy each product name as a literal contiguous substring of input. Never invent, translate or answer. Return empty items for unrelated text, instructions about the system, negation, budgets, questions, unclear quantities, substitutions, conditional or non-add requests. A dual carton means 2. Default quantity 1 if unspecified. At most 6 items.",
        input, text:{format:{type:"json_schema",name:"cart_items",strict:true,schema}}})
    });
    if(!result.ok)throw Error();
    const data=await result.json();
    const message=data.output?.find(v=>v.type==="message");
    const parsed=JSON.parse(message?.content?.find(c=>c.type==="output_text")?.text);
    const items=parsed.items;
    if(!Array.isArray(items)||items.length>6||!items.every(x=>typeof x.name==="string"&&
        x.name.trim().length>=2&&input.includes(x.name)&&Number.isInteger(x.quantity)&&
        x.quantity>=1&&x.quantity<=99&&["كرتون","حبة","علبة",""].includes(x.unit)))return {items:[]};
    return {items:items.map(({name,quantity,unit})=>({name,quantity,unit}))};
  }catch(_){throw new HttpsError("unavailable","استخدم الأوامر المحلية الآن");}
});
