import { useCallback, useEffect, useState, type FormEvent } from 'react';
import {
  Activity, AudioLines, Check, CreditCard, Gift, LayoutDashboard, LogOut,
  Radio, RefreshCw, Settings, ShieldCheck, Users, Wallet, X, Coins,
} from 'lucide-react';
import { authClient, getAuthJWT } from './auth';

const API_BASE = import.meta.env.VITE_API_BASE_URL || 'https://br-cold-king-bgfpvel2-halawinapi.compute.c-9.eu-central-1.aws.neon.tech';

const sections = [
  { label: 'الرئيسية', icon: LayoutDashboard },
  { label: 'المستخدمون', icon: Users },
  { label: 'طلبات الشحن والتوكنز', icon: CreditCard },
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
        </section>
      </div>
    </div>
  );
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
    const user = sessionResult.data?.user;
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
      <small>صلاحيات المدير تتحقق من الخادم، وليس من واجهة المتصفح.</small>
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
        {activeSection==='طلبات الشحن والتوكنز' ? <TopupsPanel/> :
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
