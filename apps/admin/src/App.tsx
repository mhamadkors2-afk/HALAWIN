import { useCallback, useEffect, useState, type FormEvent } from 'react';
import {
  Activity, AudioLines, Check, CreditCard, Gift, LayoutDashboard, LogOut,
  Radio, RefreshCw, Settings, ShieldCheck, Users, Wallet, X, Coins, UserPlus,
} from 'lucide-react';
import { authClient, getAuthJWT } from './auth';

const API_BASE = import.meta.env.VITE_API_BASE_URL || 'https://etiyqwwqyvhchyvdneme.supabase.co/functions/v1/halawin-api';

const sections = [
  { label: 'الرئيسية', icon: LayoutDashboard },
  { label: 'المستخدمون', icon: Users },
  { label: 'طلبات الشحن والتوكنز', icon: CreditCard },
  { label: 'الإحالات والمكافآت', icon: UserPlus },
  { label: 'الاشتراكات', icon: CreditCard },
  { label: 'عجلة الجوائز والمخزون', icon: Gift },
  { label: 'المحفظة والاقتصاد', icon: Wallet },
  { label: 'المكافآت والهدايا', icon: Gift },
  { label: 'المسابقات والفعاليات', icon: Activity },
  { label: 'الراديو والغرفة المباشرة', icon: AudioLines },
  { label: 'الإشراف والأمان', icon: ShieldCheck },
  { label: 'الإعدادات', icon: Settings },
];

type AccessState = 'loading' | 'signed_out' | 'not_admin' | 'ready' | 'error';
type TopupOrder = {
  id: string; display_name: string | null; phone_e164: string;
  payable_amount_syp: string; tokens_to_credit: string; wallet_amount_syp: string; credit_unit_code: string; exchange_rate_syp_per_token: string;
  transfer_reference: string; status: string; admin_note: string | null;
  user_note: string | null; created_at: string;
};

async function authHeaders() {
  const token = await getAuthJWT();
  if (!token) throw new Error('admin_session_missing');
  return { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` };
}

function TopupsPanel() {
  const [orders, setOrders] = useState<TopupOrder[]>([]);
  const [price, setPrice] = useState('');
  const [instructions, setInstructions] = useState('');
  const [paymentUrl, setPaymentUrl] = useState('');
  const [enabled, setEnabled] = useState(false);
  const [query, setQuery] = useState('');
  const [users, setUsers] = useState<Array<{id:string;phone_e164:string;display_name:string|null}>>([]);
  const [selectedUser, setSelectedUser] = useState('');
  const [tokens, setTokens] = useState('');
  const [reason, setReason] = useState('');
  const [freeSpinCount,setFreeSpinCount]=useState('1');
  const [freeSpinReason,setFreeSpinReason]=useState('');
  const [message, setMessage] = useState('');
  const [error, setError] = useState(false);
  const [busy, setBusy] = useState(false);

  const refresh = useCallback(async () => {
    setBusy(true); setMessage('');
    try {
      const headers = await authHeaders();
      const [topupsResponse, settingsResponse] = await Promise.all([
        fetch(`${API_BASE}/api/v1/admin/topups`, { headers }),
        fetch(`${API_BASE}/api/v1/admin/economy/topup-settings`, { headers }),
      ]);
      if (!topupsResponse.ok) throw new Error(topupsResponse.status === 403 ? 'ليس لديك صلاحية مراجعة طلبات الشحن.' : 'تعذر تحميل طلبات الشحن.');
      if (!settingsResponse.ok) throw new Error('تعذر تحميل إعدادات سعر التوكن.');
      const topups = await topupsResponse.json() as {orders:TopupOrder[]};
      const settingData = await settingsResponse.json() as {settings: {price_syp_per_token:string|null;sham_cash_instructions:string|null;sham_cash_payment_url:string|null;enabled:boolean}};
      setOrders(topups.orders ?? []);
      setPrice(settingData.settings?.price_syp_per_token ?? '');
      setInstructions(settingData.settings?.sham_cash_instructions ?? '');
      setPaymentUrl(settingData.settings?.sham_cash_payment_url ?? '');
      setEnabled(Boolean(settingData.settings?.enabled));
    } catch (e) {
      setError(true); setMessage(e instanceof Error ? e.message : 'حدث خطأ أثناء تحميل البيانات.');
    } finally { setBusy(false); }
  }, []);

  useEffect(() => { void refresh(); }, [refresh]);

  async function review(order: TopupOrder, decision: 'approve'|'reject') {
    const creditLabel = order.credit_unit_code === 'WALLET'
      ? `رصيد محفظة ${Number(order.wallet_amount_syp).toLocaleString('ar-SY')} ل.س`
      : `${Number(order.tokens_to_credit).toLocaleString('en-US')} توكنز`;
    const prompt = decision === 'approve'
      ? `تأكيد استلام ${Number(order.payable_amount_syp).toLocaleString('ar-SY')} ل.س وإضافة ${creditLabel}؟`
      : 'تأكيد رفض طلب الشحن؟';
    if (!window.confirm(prompt)) return;
    setBusy(true); setMessage('');
    try {
      const headers = await authHeaders();
      const response = await fetch(`${API_BASE}/api/v1/admin/topups/${order.id}/review`, {
        method:'POST', headers, body:JSON.stringify({decision, note: decision==='reject' ? 'لم يتم تأكيد وصول التحويل.' : 'تم التحقق من التحويل يدوياً.'}),
      });
      const data = await response.json() as {error?:string;creditedAmount?:string;creditUnit?:string};
      if (!response.ok) throw new Error(data.error ?? 'تعذر مراجعة الطلب.');
      setError(false);
      setMessage(decision==='approve' ? `تم اعتماد الطلب وإضافة ${data.creditUnit==='WALLET'?`${data.creditedAmount} ل.س إلى المحفظة`:`${data.creditedAmount} توكنز`}.` : 'تم رفض طلب الشحن.');
      await refresh();
    } catch(e) { setError(true); setMessage(e instanceof Error ? e.message : 'تعذر تنفيذ العملية.'); }
    finally { setBusy(false); }
  }

  async function saveSettings(event: FormEvent<HTMLFormElement>) {
    event.preventDefault(); setBusy(true); setMessage('');
    try {
      const headers = await authHeaders();
      const response = await fetch(`${API_BASE}/api/v1/admin/economy/topup-settings`, {
        method:'PUT', headers,
        body:JSON.stringify({
          priceSypPerToken: price.trim() ? price.trim() : null,
          instructions: instructions.trim() || null,
          paymentUrl: paymentUrl.trim() || null,
          enabled,
        }),
      });
      const data = await response.json() as {error?:string};
      if (!response.ok) throw new Error(data.error ?? 'تعذر حفظ الإعدادات.');
      setError(false); setMessage('تم حفظ إعدادات الشحن. سيُستخدم السعر الجديد للطلبات القادمة فقط.');
      await refresh();
    } catch(e) { setError(true); setMessage(e instanceof Error ? e.message : 'تعذر حفظ الإعدادات.'); }
    finally { setBusy(false); }
  }

  async function searchUsers(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    try {
      const headers = await authHeaders();
      const response = await fetch(`${API_BASE}/api/v1/admin/users/search?q=${encodeURIComponent(query)}`,{headers});
      const data = await response.json() as {users:Array<{id:string;phone_e164:string;display_name:string|null}>;error?:string};
      if(!response.ok) throw new Error(data.error ?? 'تعذر البحث عن المستخدم.');
      setUsers(data.users ?? []); setSelectedUser('');
    } catch(e) { setError(true); setMessage(e instanceof Error ? e.message : 'تعذر البحث.'); }
  }

  async function addTokens(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if(!selectedUser) return;
    setBusy(true); setMessage('');
    try {
      const headers = await authHeaders();
      const response = await fetch(`${API_BASE}/api/v1/admin/tokens/adjust`,{
        method:'POST',headers,
        body:JSON.stringify({userId:selectedUser,tokens,reason,idempotencyKey:crypto.randomUUID()}),
      });
      const data = await response.json() as {error?:string;tokensAdded?:string};
      if(!response.ok) throw new Error(data.error ?? 'تعذرت إضافة التوكنز.');
      setError(false); setMessage(`تمت إضافة ${data.tokensAdded} توكنز إلى الحساب.`);
      setTokens(''); setReason(''); setSelectedUser('');
      await refresh();
    } catch(e) { setError(true); setMessage(e instanceof Error ? e.message : 'تعذرت إضافة التوكنز.'); }
    finally { setBusy(false); }
  }

  async function grantFreeSpins(event:FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if(!selectedUser) return;
    setBusy(true);setMessage('');
    try {
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/free-spins/grant`,{
        method:'POST',headers,
        body:JSON.stringify({userId:selectedUser,count:Number(freeSpinCount),reason:freeSpinReason,idempotencyKey:crypto.randomUUID()}),
      });
      const data=await response.json() as {error?:string;granted?:number};
      if(!response.ok)throw new Error(data.error??'تعذر منح اللفات المجانية.');
      setError(false);setMessage(`تم منح ${data.granted} لفات مجانية للمستخدم.`);
      setFreeSpinCount('1');setFreeSpinReason('');
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر منح اللفات المجانية.');}
    finally{setBusy(false);}
  }

  const pending = orders.filter(o=>o.status==='pending');
  return (
    <div className="topups-page">
      <div className="page-heading">
        <div><p className="eyebrow">TOKEN ECONOMY</p><h2>الشحن وإدارة التوكنز</h2><p>راجع تحويلات شام كاش يدوياً قبل إصدار التوكنز.</p></div>
        <button className="secondary-button" onClick={()=>void refresh()} disabled={busy}><RefreshCw size={16}/> تحديث</button>
      </div>
      {message && <div className={error?'inline-error':'inline-success'}>{message}</div>}
      <div className="topup-summary">
        <article className="panel-card"><span>طلبات بانتظار المراجعة</span><strong>{pending.length}</strong></article>
        <article className="panel-card"><span>إجمالي الطلبات المعروضة</span><strong>{orders.length}</strong></article>
        <article className="panel-card"><span>حالة الشحن</span><strong>{enabled && price ? 'مفعّل' : 'متوقف'}</strong></article>
      </div>
      <section className="panel-card">
        <div className="panel-title"><div><h3>طلبات شحن شام كاش</h3><p>لا تعتمد الطلب إلا بعد التأكد من وصول المبلغ فعلياً.</p></div><span className="count-badge">{pending.length} معلّق</span></div>
        {orders.length===0 ? <p className="empty-state">لا توجد طلبات شحن حتى الآن.</p> :
          <div className="orders-list">{orders.map(order=>(
            <article className="order-card" key={order.id}>
              <div className="order-main">
                <div><strong>{order.display_name || 'مستخدم جديد'}</strong><small>{order.phone_e164}</small></div>
                <span className={order.status==='pending'?'state-pending':order.status==='approved'?'state-approved':'state-rejected'}>{order.status==='pending'?'بانتظار المراجعة':order.status==='approved'?'مقبول':'مرفوض'}</span>
              </div>
              <div className="order-data">
                <div><small>المبلغ</small><strong>{Number(order.payable_amount_syp).toLocaleString('ar-SY')} ل.س</strong></div>
                <div><small>{order.credit_unit_code==='WALLET'?'رصيد المحفظة':'التوكنز'}</small><strong>{order.credit_unit_code==='WALLET'?`${Number(order.wallet_amount_syp).toLocaleString('ar-SY')} ل.س`:Number(order.tokens_to_credit).toLocaleString('en-US')}</strong></div>
                <div><small>رقم التحويل</small><strong dir="ltr">{order.transfer_reference}</strong></div>
                <div><small>سعر التوكن</small><strong>{Number(order.exchange_rate_syp_per_token).toLocaleString('ar-SY')} ل.س</strong></div>
              </div>
              {order.user_note && <p className="order-note">ملاحظة المستخدم: {order.user_note}</p>}
              {order.admin_note && <p className="order-note">ملاحظة الإدارة: {order.admin_note}</p>}
              {order.status==='pending' && <div className="button-row">
                <button className="approve-button" disabled={busy} onClick={()=>void review(order,'approve')}><Check size={15}/> قبول وإضافة الرصيد</button>
                <button className="reject-button" disabled={busy} onClick={()=>void review(order,'reject')}><X size={15}/> رفض</button>
              </div>}
            </article>
          ))}</div>}
      </section>
      <div className="panel-grid">
        <section className="panel-card">
          <div className="panel-title"><div><h3>إعدادات سعر التوكن وشام كاش</h3><p>لا يمكن للمستخدم إرسال طلب شحن قبل تفعيل السعر.</p></div><Coins size={22}/></div>
          <form className="admin-form" onSubmit={saveSettings}>
            <label>سعر التوكن الواحد بالليرة السورية</label>
            <input type="number" min="1" step="1" value={price} onChange={e=>setPrice(e.target.value)} placeholder="أدخل السعر المعتمد"/>
            <label>تعليمات التحويل عبر شام كاش</label>
            <textarea rows={4} value={instructions} onChange={e=>setInstructions(e.target.value)} placeholder="اسم المستفيد، رقم المحفظة، تعليمات التحويل..."/>
            <label>رابط التحويل (اختياري)</label>
            <input type="url" value={paymentUrl} onChange={e=>setPaymentUrl(e.target.value)} placeholder="https://..."/>
            <label className="toggle-line"><input type="checkbox" checked={enabled} onChange={e=>setEnabled(e.target.checked)}/> تفعيل استقبال طلبات الشحن</label>
            <button className="primary-button" disabled={busy}>حفظ الإعدادات</button>
          </form>
        </section>
        <section className="panel-card">
          <div className="panel-title"><div><h3>إضافة توكنز يدوياً</h3><p>ابحث عن المستخدم برقم هاتفه ثم أضف الكمية مع سبب واضح.</p></div><Gift size={22}/></div>
          <form className="admin-form" onSubmit={searchUsers}>
            <label>رقم الهاتف أو جزء منه</label>
            <div className="search-row"><input value={query} onChange={e=>setQuery(e.target.value)} placeholder="09XXXXXXXX" minLength={3}/><button className="secondary-button">بحث</button></div>
          </form>
          {users.length>0 && <div className="user-results">{users.map(user=>(
            <button type="button" className={selectedUser===user.id?'user-result selected':'user-result'} key={user.id} onClick={()=>setSelectedUser(user.id)}>
              <strong>{user.display_name || 'بدون اسم'}</strong><span>{user.phone_e164}</span>
            </button>
          ))}</div>}
          {selectedUser && <form className="admin-form" onSubmit={addTokens}>
            <label>كمية التوكنز</label><input type="number" min="1" step="1" required value={tokens} onChange={e=>setTokens(e.target.value)}/>
            <label>سبب الإضافة</label><textarea rows={3} required value={reason} onChange={e=>setReason(e.target.value)} placeholder="مثلاً: تعويض معتمد أو مكافأة إدارية"/>
            <button className="primary-button" disabled={busy}>تأكيد الإضافة عبر الدفتر</button>
          </form>}
          {selectedUser && <form className="admin-form" onSubmit={grantFreeSpins}>
            <label>عدد اللفات المجانية</label><input type="number" min="1" max="100" step="1" required value={freeSpinCount} onChange={e=>setFreeSpinCount(e.target.value)}/>
            <label>سبب منح اللفات</label><textarea rows={2} required value={freeSpinReason} onChange={e=>setFreeSpinReason(e.target.value)} placeholder="مثلاً: حملة ترويجية أو تعويض"/>
            <button className="secondary-button" disabled={busy}>منح لفات مجانية</button>
          </form>}
        </section>
      </div>
    </div>
  );
}


type WheelSegmentDraft = {
  code:string;label:string;prizeType:string;prizeValue:string;probabilityBps:string;inventoryId:string;imageUrl:string;startsAt:string;endsAt:string;isActive:boolean;
};

function WheelAdminPanel() {
  const [inventory,setInventory]=useState<Array<Record<string,unknown>>>([]);
  const [versions,setVersions]=useState<Array<Record<string,unknown>>>([]);
  const [claims,setClaims]=useState<Array<Record<string,unknown>>>([]);
  const [selectedVersion,setSelectedVersion]=useState('');
  const [enabled,setEnabled]=useState(false);
  const [tokenCost,setTokenCost]=useState('0');
  const [dailyFree,setDailyFree]=useState('0');
  const [segments,setSegments]=useState<WheelSegmentDraft[]>([]);
  const [itemCode,setItemCode]=useState('');
  const [itemTitle,setItemTitle]=useState('');
  const [itemCategory,setItemCategory]=useState('physical');
  const [itemCost,setItemCost]=useState('0');
  const [itemValue,setItemValue]=useState('0');
  const [itemStock,setItemStock]=useState('');
  const [itemImage,setItemImage]=useState('');
  const [funding,setFunding]=useState('admin');
  const [sponsor,setSponsor]=useState('');
  const [message,setMessage]=useState('');
  const [error,setError]=useState(false);
  const [busy,setBusy]=useState(false);

  const refresh=useCallback(async()=>{
    setBusy(true);
    try{
      const headers=await authHeaders();
      const [wheelRes,versionRes,claimsRes]=await Promise.all([
        fetch(`${API_BASE}/api/v1/admin/wheel`,{headers}),
        fetch(`${API_BASE}/api/v1/admin/wheel/versions`,{headers}),
        fetch(`${API_BASE}/api/v1/admin/prize-claims`,{headers}),
      ]);
      for(const response of [wheelRes,versionRes,claimsRes]){
        if(!response.ok)throw new Error(response.status===403?'لا تملك صلاحية إدارة العجلة والجوائز.':'تعذر تحميل بيانات العجلة.');
      }
      const wheel=await wheelRes.json() as {config:Record<string,unknown>;inventory:Array<Record<string,unknown>>;segments:Array<Record<string,unknown>>};
      const versionData=await versionRes.json() as {versions:Array<Record<string,unknown>>};
      const claimData=await claimsRes.json() as {claims:Array<Record<string,unknown>>};
      setInventory(wheel.inventory??[]);
      setVersions(versionData.versions??[]);
      setClaims(claimData.claims??[]);
      setEnabled(Boolean(wheel.config?.enabled));
      setTokenCost(String(wheel.config?.token_cost??'0'));
      setDailyFree(String(wheel.config?.daily_free_spins??'0'));
      setSelectedVersion(String(wheel.config?.current_version_id??''));
      setSegments((wheel.segments??[]).map((s:Record<string,unknown>)=>({
        code:String(s.code??''),label:String(s.label??''),prizeType:String(s.prize_type??'TOKENS'),
        prizeValue:String(s.prize_value??'1'),probabilityBps:String(s.probability_bps??'0'),
        inventoryId:String(s.inventory_id??''),imageUrl:String(s.image_url??''),
        startsAt:s.starts_at?new Date(String(s.starts_at)).toISOString().slice(0,16):'',
        endsAt:s.ends_at?new Date(String(s.ends_at)).toISOString().slice(0,16):'',
        isActive:s.is_active===true,
      })));
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر تحميل إعدادات العجلة.');}
    finally{setBusy(false);}
  },[]);
  useEffect(()=>{void refresh();},[refresh]);

  function updateSegment(index:number,key:keyof WheelSegmentDraft,value:string|boolean){
    setSegments(current=>current.map((segment,i)=>i===index?{...segment,[key]:value}:segment));
  }

  async function createInventory(event:FormEvent<HTMLFormElement>){
    event.preventDefault();setBusy(true);setMessage('');
    try{
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/wheel/inventory`,{
        method:'POST',headers,body:JSON.stringify({
          code:itemCode,title:itemTitle,category:itemCategory,unitCostSyp:Number(itemCost),
          estimatedValueSyp:Number(itemValue),stockTotal:itemStock.trim()?Number(itemStock):null,
          stockRemaining:itemStock.trim()?Number(itemStock):0,fundingSource:funding,
          sponsorName:sponsor.trim()||null,imageUrl:itemImage.trim()||null,
        }),
      });
      const data=await response.json() as {error?:string};
      if(!response.ok)throw new Error(data.error??'تعذر إضافة الجائزة للمخزون.');
      setError(false);setMessage('تمت إضافة الجائزة إلى المخزون.');
      setItemCode('');setItemTitle('');setItemCost('0');setItemValue('0');setItemStock('');setItemImage('');setSponsor('');
      await refresh();
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر إضافة الجائزة.');}
    finally{setBusy(false);}
  }

  async function createVersion(event:FormEvent<HTMLFormElement>){
    event.preventDefault();
    const total=segments.reduce((sum,s)=>sum+(Number(s.probabilityBps)||0),0);
    if(segments.length<2||total!==10000){setError(true);setMessage(`يجب أن تكون هناك خانتان على الأقل، ومجموع الاحتمالات ${total} نقطة أساس من 10000.`);return;}
    setBusy(true);setMessage('');
    try{
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/wheel/versions`,{
        method:'POST',headers,body:JSON.stringify({
          notes:'إصدار احتمالات منشور من الإدارة',publish:true,enabled:true,
          tokenCost:Number(tokenCost),dailyFreeSpins:Number(dailyFree),
          segments:segments.map(s=>({
            ...s,prizeValue:Number(s.prizeValue),probabilityBps:Number(s.probabilityBps),
            inventoryId:s.prizeType==='PHYSICAL'?s.inventoryId:null,
            imageUrl:s.imageUrl.trim()||null,
            startsAt:s.startsAt?new Date(s.startsAt).toISOString():null,
            endsAt:s.endsAt?new Date(s.endsAt).toISOString():null,
          })),
        }),
      });
      const data=await response.json() as {error?:string;version?:{id:string;version_number:number}};
      if(!response.ok)throw new Error(data.error??'تعذر إنشاء إصدار الاحتمالات.');
      setSelectedVersion(data.version?.id??'');
      setError(false);setMessage(`تم حفظ ونشر الإصدار رقم ${data.version?.version_number} وتفعيله للمستخدمين.`);
      await refresh();
      if(data.version?.id)setSelectedVersion(data.version.id);
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر إنشاء الإصدار.');}
    finally{setBusy(false);}
  }

  async function saveWheelSettings(event:FormEvent<HTMLFormElement>){
    event.preventDefault();setBusy(true);setMessage('');
    try{
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/wheel/settings`,{
        method:'PUT',headers,body:JSON.stringify({
          enabled,tokenCost:Number(tokenCost),dailyFreeSpins:Number(dailyFree),currentVersionId:selectedVersion||null,
        }),
      });
      const data=await response.json() as {error?:string};
      if(!response.ok)throw new Error(data.error??'تعذر حفظ إعدادات العجلة.');
      setError(false);setMessage('تم حفظ إعدادات العجلة وتفعيل الإصدار المحدد وفق الاحتمالات المحفوظة.');
      await refresh();
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر حفظ إعدادات العجلة.');}
    finally{setBusy(false);}
  }

  async function reviewClaim(claim:Record<string,unknown>,action:'approve'|'ready'|'deliver'|'cancel'){
    const deliveryReference=action==='deliver'?window.prompt('أدخل رقم إثبات التسليم أو مرجعه:')??'':undefined;
    if(action==='deliver'&&!deliveryReference)return;
    if(!window.confirm('تأكيد تغيير حالة مطالبة الجائزة؟'))return;
    setBusy(true);
    try{
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/prize-claims/${claim.id}/review`,{
        method:'POST',headers,body:JSON.stringify({action,deliveryReference,note:action==='cancel'?'تم الإلغاء وفق سياسة المطالبات.':undefined}),
      });
      const data=await response.json() as {error?:string};
      if(!response.ok)throw new Error(data.error??'تعذر تحديث المطالبة.');
      setError(false);setMessage('تم تحديث حالة المطالبة.');await refresh();
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر تحديث المطالبة.');}
    finally{setBusy(false);}
  }

  const prizeTypes=['TOKENS','POINTS','WALLET_CREDIT','CASH_REWARD','PHYSICAL','COUPON','SUBSCRIPTION','FREE_SPIN','NO_PRIZE'];
  return <div className="topups-page">
    <div className="page-heading"><div><p className="eyebrow">PRIZE ENGINE</p><h2>عجلة الجوائز والمخزون</h2><p>الإدارة تتحكم بالإعدادات والاحتمالات؛ الخادم وحده يختار نتيجة الدوران.</p></div>
      <button className="secondary-button" onClick={()=>void refresh()} disabled={busy}><RefreshCw size={16}/> تحديث</button></div>
    {message&&<div className={error?'inline-error':'inline-success'}>{message}</div>}
    <section className="panel-card">
      <div className="panel-title"><div><h3>إعدادات العجلة</h3><p>لا تُفعّل العجلة دون إصدار احتمالات مجموعُه 10000 نقطة أساس.</p></div><Settings size={22}/></div>
      <form className="admin-form" onSubmit={saveWheelSettings}>
        <div className="form-grid">
          <div><label>تكلفة اللفة بالتوكنز</label><input type="number" min="0" step="1" value={tokenCost} onChange={e=>setTokenCost(e.target.value)}/></div>
          <div><label>اللفات المجانية اليومية لكل مستخدم</label><input type="number" min="0" max="100" step="1" value={dailyFree} onChange={e=>setDailyFree(e.target.value)}/></div>
        </div>
        <label>إصدار الاحتمالات المعتمد</label>
        <select value={selectedVersion} onChange={e=>setSelectedVersion(e.target.value)}>
          <option value="">لا يوجد إصدار</option>
          {versions.map(v=><option key={String(v.id)} value={String(v.id)}>الإصدار {String(v.version_number)} • {String(v.status)} • {String(v.total_probability_bps)} / 10000</option>)}
        </select>
        <label className="toggle-line"><input type="checkbox" checked={enabled} onChange={e=>setEnabled(e.target.checked)}/> تفعيل العجلة للمستخدمين</label>
        <button className="primary-button" disabled={busy}>حفظ إعدادات العجلة</button>
      </form>
    </section>
    <div className="panel-grid">
      <section className="panel-card">
        <div className="panel-title"><div><h3>مخزون الجوائز</h3><p>أدخل المنتجات وتكلفتها والجهة الممولة والمخزون المتاح.</p></div><Gift size={22}/></div>
        <form className="admin-form" onSubmit={createInventory}>
          <label>رمز الجائزة</label><input required value={itemCode} onChange={e=>setItemCode(e.target.value)} placeholder="phone_model_x"/>
          <label>اسم الجائزة</label><input required value={itemTitle} onChange={e=>setItemTitle(e.target.value)}/>
          <label>التصنيف</label><select value={itemCategory} onChange={e=>setItemCategory(e.target.value)}><option value="physical">جائزة عينية</option><option value="coupon">قسيمة</option><option value="other">أخرى</option></select>
          <div className="form-grid">
            <div><label>تكلفة الوحدة على الإدارة (ل.س)</label><input type="number" min="0" value={itemCost} onChange={e=>setItemCost(e.target.value)}/></div>
            <div><label>القيمة التقديرية (ل.س)</label><input type="number" min="0" value={itemValue} onChange={e=>setItemValue(e.target.value)}/></div>
          </div>
          <label>رابط صورة الجائزة</label><input type="url" value={itemImage} onChange={e=>setItemImage(e.target.value)} placeholder="https://..."/>
          <label>المخزون الكلي (اتركه فارغاً لمخزون غير محدود)</label><input type="number" min="0" value={itemStock} onChange={e=>setItemStock(e.target.value)}/>
          <label>جهة التمويل</label><select value={funding} onChange={e=>setFunding(e.target.value)}><option value="admin">الإدارة</option><option value="sponsor">راعٍ خارجي</option><option value="shared">تمويل مشترك</option></select>
          {funding==='sponsor'&&<><label>اسم الراعي</label><input required value={sponsor} onChange={e=>setSponsor(e.target.value)}/></>}
          <button className="primary-button" disabled={busy}>إضافة الجائزة للمخزون</button>
        </form>
        <div className="inventory-list">{inventory.map(item=><div className="inventory-row" key={String(item.id)}>
          <div><strong>{String(item.title)}</strong><small>{String(item.code)} • {String(item.funding_source)}</small></div>
          <span>{item.stock_total===null?'غير محدود':String(item.stock_remaining)+' / '+String(item.stock_total)}</span>
        </div>)}</div>
      </section>
      <section className="panel-card">
        <div className="panel-title"><div><h3>إنشاء إصدار احتمالات</h3><p>مجموع الاحتمالات يجب أن يساوي 10000 نقطة أساس (100%).</p></div><Activity size={22}/></div>
        <div className="segment-list">{segments.map((segment,index)=><div className="segment-editor" key={index}>
          <div className="segment-heading"><strong>الخانة {index+1}</strong><button type="button" className="text-button" onClick={()=>setSegments(s=>s.filter((_,i)=>i!==index))}>حذف</button></div>
          <label>الرمز</label><input value={segment.code} onChange={e=>updateSegment(index,'code',e.target.value)}/>
          <label>اسم الجائزة</label><input value={segment.label} onChange={e=>updateSegment(index,'label',e.target.value)}/>
          <div className="form-grid">
            <div><label>نوع الجائزة</label><select value={segment.prizeType} onChange={e=>updateSegment(index,'prizeType',e.target.value)}>{prizeTypes.map(t=><option key={t} value={t}>{t}</option>)}</select></div>
            <div><label>قيمة الجائزة</label><input type="number" min="0" value={segment.prizeValue} onChange={e=>updateSegment(index,'prizeValue',e.target.value)}/></div>
          </div>
          <label>الاحتمال (نقطة أساس من 10000)</label><input type="number" min="0" max="10000" value={segment.probabilityBps} onChange={e=>updateSegment(index,'probabilityBps',e.target.value)}/>
          <label>رابط صورة الخانة (اختياري)</label><input type="url" value={segment.imageUrl} onChange={e=>updateSegment(index,'imageUrl',e.target.value)} placeholder="https://..."/>
          <div className="form-grid"><div><label>بداية العرض (اختياري)</label><input type="datetime-local" value={segment.startsAt} onChange={e=>updateSegment(index,'startsAt',e.target.value)}/></div><div><label>نهاية العرض (اختياري)</label><input type="datetime-local" value={segment.endsAt} onChange={e=>updateSegment(index,'endsAt',e.target.value)}/></div></div>
          {segment.prizeType==='PHYSICAL'&&<><label>عنصر المخزون</label><select value={segment.inventoryId} onChange={e=>updateSegment(index,'inventoryId',e.target.value)}><option value="">اختر جائزة</option>{inventory.filter(i=>i.category==='physical').map(i=><option key={String(i.id)} value={String(i.id)}>{String(i.title)} • متاح {String(i.stock_remaining)}</option>)}</select></>}
        </div>)}</div>
        <div className="button-row">
          <button type="button" className="secondary-button" onClick={()=>setSegments(s=>[...s,{code:`segment_${s.length+1}`,label:'',prizeType:'TOKENS',prizeValue:'1',probabilityBps:'0',inventoryId:'',imageUrl:'',startsAt:'',endsAt:'',isActive:true}])}>إضافة خانة</button>
          <span className="probability-total">المجموع: {segments.reduce((sum,s)=>sum+(Number(s.probabilityBps)||0),0)} / 10000</span>
        </div>
        <form className="admin-form" onSubmit={createVersion}><button className="primary-button" disabled={busy||segments.length<2}>حفظ ونشر الخانات للمستخدمين</button></form>
      </section>
    </div>
    <section className="panel-card">
      <div className="panel-title"><div><h3>مطالبات الجوائز والتسليم</h3><p>كل فوز نقدي أو عيني أو قسيمة أو اشتراك يمر بمراجعة وتوثيق. الجائزة النقدية تُصرف يدوياً خارج المحفظة، ويجب إدخال مرجع إثبات الصرف قبل إغلاق المطالبة.</p></div><ShieldCheck size={22}/></div>
      {claims.length===0?<p className="empty-state">لا توجد مطالبات جوائز بعد.</p>:<div className="orders-list">{claims.map(claim=><article className="order-card" key={String(claim.id)}>
        <div className="order-main"><div><strong>{String(claim.prize_name)}</strong><small>{String(claim.display_name??'مستخدم')} • {String(claim.phone_e164)}</small></div><span className="count-badge">{String(claim.status)}</span></div>
        <p className="order-note">رمز المطالبة: {String(claim.claim_code??'—')} • {String(claim.inventory_title??claim.prize_type)}{claim.prize_type==='CASH_REWARD'?` • المبلغ: ${String(claim.prize_value)} ${String(claim.currency_code??'SYP')}`:''}</p>
        <div className="button-row">
          {claim.status==='pending_review'&&<button className="approve-button" disabled={busy} onClick={()=>void reviewClaim(claim,'approve')}>اعتماد</button>}
          {claim.status==='approved'&&<button className="approve-button" disabled={busy} onClick={()=>void reviewClaim(claim,'ready')}>جاهز للتسليم</button>}
          {claim.status==='ready_for_delivery'&&<button className="approve-button" disabled={busy} onClick={()=>void reviewClaim(claim,'deliver')}>تأكيد التسليم</button>}
          {['pending_review','approved','ready_for_delivery'].includes(String(claim.status))&&<button className="reject-button" disabled={busy} onClick={()=>void reviewClaim(claim,'cancel')}>إلغاء المطالبة</button>}
        </div>
      </article>)}</div>}
    </section>
  </div>;
}

type ReferralRow = {
  id:string;status:string;referral_code:string;created_at:string;qualified_at:string|null;review_note:string|null;
  referrer_phone:string;referrer_name:string|null;referred_phone:string;referred_name:string|null;
};

function ReferralAdminPanel(){
  const [rows,setRows]=useState<ReferralRow[]>([]);
  const [enabled,setEnabled]=useState(false);
  const [referrerTokens,setReferrerTokens]=useState('0');
  const [referredTokens,setReferredTokens]=useState('0');
  const [referrerSpins,setReferrerSpins]=useState('0');
  const [referredSpins,setReferredSpins]=useState('0');
  const [message,setMessage]=useState('');
  const [error,setError]=useState(false);
  const [busy,setBusy]=useState(false);

  const refresh=useCallback(async()=>{
    setBusy(true);
    try{
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/referrals`,{headers});
      if(!response.ok)throw new Error(response.status===403?'لا تملك صلاحية إدارة الإحالات.':'تعذر تحميل الإحالات.');
      const data=await response.json() as {settings:Record<string,unknown>;referrals:ReferralRow[]};
      const setting=data.settings;
      setRows(data.referrals??[]);
      setEnabled(Boolean(setting?.enabled));
      setReferrerTokens(String(setting?.referrer_tokens??'0'));
      setReferredTokens(String(setting?.referred_tokens??'0'));
      setReferrerSpins(String(setting?.referrer_free_spins??'0'));
      setReferredSpins(String(setting?.referred_free_spins??'0'));
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر تحميل بيانات الإحالات.');}
    finally{setBusy(false);}
  },[]);
  useEffect(()=>{void refresh();},[refresh]);

  async function saveSettings(event:FormEvent<HTMLFormElement>){
    event.preventDefault();setBusy(true);setMessage('');
    try{
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/referrals/settings`,{
        method:'PUT',headers,body:JSON.stringify({
          enabled,referrerTokens:Number(referrerTokens),referredTokens:Number(referredTokens),
          referrerFreeSpins:Number(referrerSpins),referredFreeSpins:Number(referredSpins),
        }),
      });
      const data=await response.json() as {error?:string};
      if(!response.ok)throw new Error(data.error??'تعذر حفظ إعدادات الإحالات.');
      setError(false);setMessage('تم حفظ قواعد المكافآت. لن تُصرف مكافآت إلا بعد اعتماد الإحالة.');
      await refresh();
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر حفظ الإعدادات.');}
    finally{setBusy(false);}
  }

  async function review(row:ReferralRow,action:'approve'|'reject'){
    if(!window.confirm(action==='approve'?'اعتماد الإحالة وإصدار المكافآت المحددة؟':'رفض الإحالة؟'))return;
    setBusy(true);setMessage('');
    try{
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/referrals/${row.id}/review`,{
        method:'POST',headers,body:JSON.stringify({action,note:action==='approve'?'تم التحقق من استيفاء شروط الإحالة.':'لم تستوفِ الإحالة شروط الأهلية.'}),
      });
      const data=await response.json() as {error?:string};
      if(!response.ok)throw new Error(data.error??'تعذرت مراجعة الإحالة.');
      setError(false);setMessage(action==='approve'?'تم اعتماد الإحالة وإصدار المكافآت.':'تم رفض الإحالة.');
      await refresh();
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذرت مراجعة الإحالة.');}
    finally{setBusy(false);}
  }

  const pending=rows.filter(row=>row.status==='pending');
  return <div className="topups-page">
    <div className="page-heading"><div><p className="eyebrow">REFERRAL PROGRAM</p><h2>الإحالات والمكافآت</h2><p>الإحالة تبقى معلقة حتى يراجعها مسؤول مخول. لا تُصدر مكافآت تلقائياً عند التسجيل.</p></div>
      <button className="secondary-button" onClick={()=>void refresh()} disabled={busy}><RefreshCw size={16}/> تحديث</button></div>
    {message&&<div className={error?'inline-error':'inline-success'}>{message}</div>}
    <div className="topup-summary">
      <article className="panel-card"><span>كل الإحالات</span><strong>{rows.length}</strong></article>
      <article className="panel-card"><span>بانتظار المراجعة</span><strong>{pending.length}</strong></article>
      <article className="panel-card"><span>مؤهلة</span><strong>{rows.filter(x=>x.status==='qualified').length}</strong></article>
    </div>
    <section className="panel-card">
      <div className="panel-title"><div><h3>قواعد مكافآت الإحالة</h3><p>حدد مكافأة الداعي والمستخدم الجديد. القيم توكنز داخلية ولفات مجانية فقط.</p></div><UserPlus size={22}/></div>
      <form className="admin-form" onSubmit={saveSettings}>
        <label className="toggle-line"><input type="checkbox" checked={enabled} onChange={e=>setEnabled(e.target.checked)}/> تفعيل برنامج المكافآت</label>
        <div className="form-grid">
          <div><label>توكنز الداعي</label><input type="number" min="0" step="1" value={referrerTokens} onChange={e=>setReferrerTokens(e.target.value)}/></div>
          <div><label>توكنز المدعو</label><input type="number" min="0" step="1" value={referredTokens} onChange={e=>setReferredTokens(e.target.value)}/></div>
          <div><label>لفات مجانية للداعي</label><input type="number" min="0" max="100" step="1" value={referrerSpins} onChange={e=>setReferrerSpins(e.target.value)}/></div>
          <div><label>لفات مجانية للمدعو</label><input type="number" min="0" max="100" step="1" value={referredSpins} onChange={e=>setReferredSpins(e.target.value)}/></div>
        </div>
        <button className="primary-button" disabled={busy}>حفظ قواعد المكافآت</button>
      </form>
    </section>
    <section className="panel-card">
      <div className="panel-title"><div><h3>سجل الإحالات</h3><p>يتم إصدار التوكنز واللفات ضمن معاملة واحدة مع سجل تدقيق.</p></div><span className="count-badge">{pending.length} معلقة</span></div>
      {rows.length===0?<p className="empty-state">لا توجد إحالات حتى الآن.</p>:<div className="orders-list">{rows.map(row=><article className="order-card" key={row.id}>
        <div className="order-main"><div><strong>{row.referrer_name??'الداعي'} ← {row.referred_name??'المستخدم الجديد'}</strong><small>{row.referrer_phone} ← {row.referred_phone}</small></div>
          <span className={row.status==='pending'?'state-pending':row.status==='qualified'?'state-approved':'state-rejected'}>{row.status==='pending'?'قيد المراجعة':row.status==='qualified'?'مؤهلة':'مرفوضة'}</span></div>
        <p className="order-note">رمز الإحالة: {row.referral_code} • {new Date(row.created_at).toLocaleString('ar')}</p>
        {row.review_note&&<p className="order-note">{row.review_note}</p>}
        {row.status==='pending'&&<div className="button-row">
          <button className="approve-button" disabled={busy||!enabled} onClick={()=>void review(row,'approve')}>اعتماد وإصدار المكافآت</button>
          <button className="reject-button" disabled={busy} onClick={()=>void review(row,'reject')}>رفض</button>
        </div>}
      </article>)}</div>}
    </section>
  </div>;
}

function SubscriptionsAdminPanel(){
  const [plans,setPlans]=useState<Array<Record<string,unknown>>>([]);
  const [editing,setEditing]=useState('');
  const [code,setCode]=useState('');
  const [title,setTitle]=useState('');
  const [description,setDescription]=useState('');
  const [duration,setDuration]=useState('30');
  const [price,setPrice]=useState('0');
  const [spins,setSpins]=useState('0');
  const [benefits,setBenefits]=useState('');
  const [active,setActive]=useState(false);
  const [message,setMessage]=useState('');
  const [error,setError]=useState(false);
  const [busy,setBusy]=useState(false);

  const refresh=useCallback(async()=>{
    setBusy(true);
    try{
      const headers=await authHeaders();
      const response=await fetch(`${API_BASE}/api/v1/admin/subscriptions/plans`,{headers});
      if(!response.ok)throw new Error(response.status===403?'لا تملك صلاحية إدارة الاشتراكات.':'تعذر تحميل الباقات.');
      const data=await response.json() as {plans:Array<Record<string,unknown>>};
      setPlans(data.plans??[]);
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر تحميل الباقات.');}
    finally{setBusy(false);}
  },[]);
  useEffect(()=>{void refresh();},[refresh]);

  function edit(plan:Record<string,unknown>){
    setEditing(String(plan.id));setCode(String(plan.code));setTitle(String(plan.title));
    setDescription(String(plan.description??''));setDuration(String(plan.duration_days));
    setPrice(String(plan.token_price));setSpins(String(plan.free_spins??0));
    setBenefits(Array.isArray(plan.benefits)?plan.benefits.map(String).join('\n'):'');
    setActive(Boolean(plan.is_active));
  }

  function reset(){
    setEditing('');setCode('');setTitle('');setDescription('');
    setDuration('30');setPrice('0');setSpins('0');setBenefits('');setActive(false);
  }

  async function save(event:FormEvent<HTMLFormElement>){
    event.preventDefault();setBusy(true);setMessage('');
    try{
      const headers=await authHeaders();
      const payload={
        code,title,description:description.trim()||null,durationDays:Number(duration),
        tokenPrice:Number(price),freeSpins:Number(spins),
        benefits:benefits.split('\n').map(x=>x.trim()).filter(Boolean),isActive:active,
      };
      const response=await fetch(editing?`${API_BASE}/api/v1/admin/subscriptions/plans/${editing}`:`${API_BASE}/api/v1/admin/subscriptions/plans`,{
        method:editing?'PUT':'POST',headers,body:JSON.stringify(payload),
      });
      const data=await response.json() as {error?:string};
      if(!response.ok)throw new Error(data.error??'تعذر حفظ الباقة.');
      setError(false);setMessage(editing?'تم تحديث الباقة.':'تم إنشاء الباقة.');
      reset();await refresh();
    }catch(e){setError(true);setMessage(e instanceof Error?e.message:'تعذر حفظ الباقة.');}
    finally{setBusy(false);}
  }

  return <div className="topups-page">
    <div className="page-heading"><div><p className="eyebrow">MEMBERSHIP PLANS</p><h2>إدارة الاشتراكات</h2><p>الباقات مدفوعة بالتوكنز الداخلية فقط، ولا يوجد تجديد تلقائي.</p></div>
      <button className="secondary-button" onClick={()=>void refresh()} disabled={busy}><RefreshCw size={16}/> تحديث</button></div>
    {message&&<div className={error?'inline-error':'inline-success'}>{message}</div>}
    <div className="panel-grid">
      <section className="panel-card">
        <div className="panel-title"><div><h3>{editing?'تعديل باقة':'إنشاء باقة جديدة'}</h3><p>حدد السعر والمدة والمزايا واللفات الإضافية.</p></div><CreditCard size={22}/></div>
        <form className="admin-form" onSubmit={save}>
          <label>رمز الباقة (إنشاء فقط)</label><input required disabled={Boolean(editing)} value={code} onChange={e=>setCode(e.target.value.toLowerCase())} placeholder="plus_monthly"/>
          <label>اسم الباقة</label><input required value={title} onChange={e=>setTitle(e.target.value)}/>
          <label>الوصف</label><textarea rows={2} value={description} onChange={e=>setDescription(e.target.value)}/>
          <div className="form-grid">
            <div><label>المدة بالأيام</label><input type="number" min="1" max="3650" required value={duration} onChange={e=>setDuration(e.target.value)}/></div>
            <div><label>السعر بالتوكنز</label><input type="number" min="0" required value={price} onChange={e=>setPrice(e.target.value)}/></div>
            <div><label>لفات مجانية</label><input type="number" min="0" max="100" required value={spins} onChange={e=>setSpins(e.target.value)}/></div>
          </div>
          <label>المزايا (ميزة في كل سطر)</label><textarea rows={4} value={benefits} onChange={e=>setBenefits(e.target.value)} placeholder="مزايا الباقة..."/>
          <label className="toggle-line"><input type="checkbox" checked={active} onChange={e=>setActive(e.target.checked)}/> نشر الباقة للمستخدمين</label>
          <div className="button-row"><button className="primary-button" disabled={busy}>حفظ الباقة</button>{editing&&<button type="button" className="secondary-button" onClick={reset}>إلغاء التعديل</button>}</div>
        </form>
      </section>
      <section className="panel-card">
        <div className="panel-title"><div><h3>الباقات المسجلة</h3><p>يمكن تعديل السعر والمزايا وإيقاف الباقة دون حذف سجل اشتراكاتها.</p></div><span className="count-badge">{plans.length} باقة</span></div>
        {plans.length===0?<p className="empty-state">لم تُنشأ باقات بعد.</p>:<div className="orders-list">{plans.map(plan=><article className="order-card" key={String(plan.id)}>
          <div className="order-main"><div><strong>{String(plan.title)}</strong><small>{String(plan.code)}</small></div>
            <span className={plan.is_active?'state-approved':'state-rejected'}>{plan.is_active?'منشورة':'متوقفة'}</span></div>
          <div className="order-data">
            <div><small>السعر</small><strong>{String(plan.token_price)} توكنز</strong></div>
            <div><small>المدة</small><strong>{String(plan.duration_days)} يوم</strong></div>
            <div><small>لفات إضافية</small><strong>{String(plan.free_spins??0)}</strong></div>
            <div><small>المزايا</small><strong>{Array.isArray(plan.benefits)?String(plan.benefits.length):'0'}</strong></div>
          </div>
          <button className="secondary-button" onClick={()=>edit(plan)}>تعديل الباقة</button>
        </article>)}</div>}
      </section>
    </div>
  </div>;
}

export default function App() {
  const [access, setAccess] = useState<AccessState>('loading');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [currentEmail, setCurrentEmail] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [dashboard, setDashboard] = useState<Record<string, unknown> | null>(null);
  const [activeSection, setActiveSection] = useState('الرئيسية');

  const verifyAdmin = useCallback(async () => {
    const sessionResult = await authClient.getSession();
    const user = sessionResult.data?.session?.user;
    if (!user) { setAccess('signed_out'); setCurrentEmail(''); return; }
    const token = await getAuthJWT();
    if (!token) { setAccess('error'); setMessage('تعذر الحصول على رمز جلسة آمن.'); return; }

    // One-time first-owner bootstrap: succeeds only for the configured, verified owner identity.
    await fetch(`${API_BASE}/api/v1/admin/bootstrap/claim-first-owner`, {
      method:'POST', headers:{Authorization:`Bearer ${token}`},
    }).catch(()=>null);

    const response = await fetch(`${API_BASE}/api/v1/admin/me`, { headers:{Authorization:`Bearer ${token}`} });
    if (response.status===403) { setAccess('not_admin'); setCurrentEmail(user.email ?? ''); return; }
    if (!response.ok) { setAccess('error'); setMessage('تعذر التحقق من صلاحيات لوحة الإدارة. تحقق من تشغيل الخادم.'); return; }
    const dashboardResponse = await fetch(`${API_BASE}/api/v1/admin/dashboard`, {headers:{Authorization:`Bearer ${token}`}});
    if (dashboardResponse.ok) setDashboard(await dashboardResponse.json() as Record<string,unknown>);
    else setDashboard(null);
    setCurrentEmail(user.email ?? '');
    setAccess('ready');
  }, []);

  useEffect(() => { void verifyAdmin().catch(()=>{setAccess('error');setMessage('تعذر الاتصال بخدمة المصادقة.');}); },[verifyAdmin]);

  async function handleSignIn(event:FormEvent<HTMLFormElement>) {
    event.preventDefault();setBusy(true);setMessage('');
    try {
      const result=await authClient.signIn.email({email,password});
      if(result.error){setMessage('تعذر تسجيل الدخول. تحقق من البريد الإلكتروني وكلمة المرور.');return;}
      await verifyAdmin();
    } catch {setMessage('تعذر الاتصال بخدمة تسجيل الدخول.');}
    finally {setBusy(false);}
  }

  async function handleOwnerSignUp() {
    const ownerEmail = 'mhamadkors2@gmail.com';
    if (email.trim().toLowerCase() !== ownerEmail) {
      setMessage('إنشاء الحساب الأول متاح لبريد المالك المعتمد فقط.');
      return;
    }
    if (password.length < 10) {
      setMessage('استخدم كلمة مرور لا تقل عن 10 أحرف.');
      return;
    }
    setBusy(true); setMessage('');
    try {
      const result = await authClient.signUp.email({ email: ownerEmail, password });
      if (result.error) {
        setMessage('تعذر إنشاء الحساب. قد يكون البريد مسجلاً مسبقاً أو إعداد التحقق يحتاج مراجعة.');
        return;
      }
      setMessage('تم إنشاء الحساب. افتح رسالة التحقق في بريدك الإلكتروني، ثم ارجع وسجّل الدخول.');
    } catch {
      setMessage('تعذر الاتصال بخدمة إنشاء الحساب.');
    } finally { setBusy(false); }
  }

  async function handleSignOut() {
    await authClient.signOut();setAccess('signed_out');setCurrentEmail('');setDashboard(null);
  }

  if(access==='loading') return <div className="auth-screen"><div className="auth-card">جارٍ التحقق من الجلسة...</div></div>;

  if(access==='signed_out'||access==='error') return (
    <div className="auth-screen"><form className="auth-card" onSubmit={handleSignIn}>
      <div className="brand auth-brand"><img className="brand-mark" src="/halawin-emblem.svg" alt=""/><span className="brand-copy">HALAWIN<small>ADMIN</small></span></div>
      <p className="eyebrow">SECURE ADMINISTRATION</p><h1>تسجيل دخول الإدارة</h1>
      <p className="auth-copy">استخدم حساب HALAWIN المصرّح له بالإدارة.</p>
      <label>البريد الإلكتروني</label><input type="email" autoComplete="username" value={email} onChange={e=>setEmail(e.target.value)} required/>
      <label>كلمة المرور</label><input type="password" autoComplete="current-password" value={password} onChange={e=>setPassword(e.target.value)} required/>
      {message&&<p className="auth-error">{message}</p>}
      <button className="auth-submit" type="submit" disabled={busy}>{busy?'جارٍ التحقق...':'دخول آمن'}</button>
      <button className="secondary-button" type="button" onClick={()=>void handleOwnerSignUp()} disabled={busy}>إنشاء حساب المالك أول مرة</button>
      <small>الحساب الأول لا يحصل على صلاحية الإدارة إلا بعد تأكيد البريد ومطابقته لهوية المالك المعتمدة.</small>
    </form></div>
  );

  if(access==='not_admin') return (
    <div className="auth-screen"><div className="auth-card">
      <div className="brand auth-brand"><img className="brand-mark" src="/halawin-emblem.svg" alt=""/><span className="brand-copy">HALAWIN<small>ADMIN</small></span></div>
      <h1>لا توجد صلاحية إدارة</h1><p className="auth-copy">الحساب {currentEmail} مسجل، لكنه غير مرتبط بدور إداري.</p>
      <button className="auth-submit" onClick={handleSignOut}>تسجيل الخروج</button>
    </div></div>
  );

  return (
    <div className="admin-shell">
      <aside className="sidebar">
        <div className="brand"><img className="brand-mark" src="/halawin-emblem.svg" alt=""/><span className="brand-copy">HALAWIN<small>ADMIN</small></span></div>
        <div className="admin-label">لوحة التحكم</div>
        <nav>{sections.map(({label,icon:Icon})=>(
          <button className={activeSection===label?'nav-item active':'nav-item'} key={label} onClick={()=>setActiveSection(label)}>
            <Icon size={18}/><span>{label}</span>
          </button>
        ))}</nav>
        <div className="sidebar-foot"><Radio size={16}/> بيئة التأسيس</div>
      </aside>
      <main className="main">
        <header className="topbar">
          <div><div className="eyebrow">HALAWIN CONTROL CENTER</div><h1>{activeSection}</h1></div>
          <div className="admin-chip"><span className="status-dot"/>{currentEmail}
            <button className="logout-button" onClick={handleSignOut} title="تسجيل الخروج"><LogOut size={16}/></button>
          </div>
        </header>
        {activeSection==='طلبات الشحن والتوكنز' ? <TopupsPanel/> : activeSection==='الإحالات والمكافآت' ? <ReferralAdminPanel/> : activeSection==='الاشتراكات' ? <SubscriptionsAdminPanel/> : activeSection==='عجلة الجوائز والمخزون' ? <WheelAdminPanel/> :
          activeSection==='الرئيسية' ? <>
            <section className="welcome"><div><p className="eyebrow">مرحباً بك في HALAWIN</p><h2>إدارة المنصة من مكان واحد</h2><p>تم التحقق من جلسة الدخول والصلاحية الإدارية عبر الخادم.</p></div>
              <div className="welcome-mark"><img src="/halawin-emblem.svg" alt=""/></div></section>
            <section className="stat-grid">
              {[
                ['المستخدمون',dashboard?.users??'—','حسابات المستخدمين'],
                ['حركات الدفتر',Array.isArray(dashboard?.transactions)?dashboard.transactions.reduce((sum:number,row)=>sum+Number((row as Record<string,unknown>).count??0),0):'—','عمليات دفتر الأستاذ'],
                ['المسابقات النشطة',Array.isArray(dashboard?.contests)?dashboard.contests.filter(row=>['active','scheduled'].includes(String((row as Record<string,unknown>).status))).length:'—','المسابقات المنشورة والمجدولة'],
                ['الغرفة المباشرة',dashboard?.roomStatus??'—','حالة الغرفة الرسمية'],
              ].map(item=>{const [label,value,note]=item as [string,unknown,string];return <article className="stat-card" key={label}><span>{label}</span><strong>{String(value)}</strong><small>{note}</small></article>;})}
            </section>
            <section className="notice"><ShieldCheck size={20}/><div><strong>حالة آمنة مبدئية</strong><p>لا يوجد سحب نقدي. تُعتمد شحنات التوكنز يدوياً بعد التحقق من التحويل، وتُسجل في دفتر الحسابات.</p></div></section>
          </> : <section className="panel-card"><h2>{activeSection}</h2><p>هذه الوحدة ضمن مراحل التنفيذ التالية. إدارة شحن التوكنز متاحة من قسم طلبات الشحن والتوكنز.</p></section>}
      </main>
    </div>
  );
}
