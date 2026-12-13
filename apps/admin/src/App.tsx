import { useCallback, useEffect, useState, type FormEvent } from 'react';
import {
  Activity, AudioLines, Gift, LayoutDashboard, LogOut, Radio,
  Settings, ShieldCheck, Users, Wallet,
} from 'lucide-react';
import { authClient, getAuthJWT } from './auth';

const API_BASE = import.meta.env.VITE_API_BASE_URL || 'https://br-cold-king-bgfpvel2-halawinapi.compute.c-9.eu-central-1.aws.neon.tech';

const sections = [
  { label: 'الرئيسية', icon: LayoutDashboard },
  { label: 'المستخدمون', icon: Users },
  { label: 'المحفظة والاقتصاد', icon: Wallet },
  { label: 'المكافآت والهدايا', icon: Gift },
  { label: 'المسابقات والفعاليات', icon: Activity },
  { label: 'الراديو والغرفة المباشرة', icon: AudioLines },
  { label: 'الإشراف والأمان', icon: ShieldCheck },
  { label: 'الإعدادات', icon: Settings },
];

type AccessState = 'loading' | 'signed_out' | 'not_admin' | 'ready' | 'error';

export default function App() {
  const [access, setAccess] = useState<AccessState>('loading');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [currentEmail, setCurrentEmail] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [dashboard, setDashboard] = useState<Record<string, unknown> | null>(null);

  const verifyAdmin = useCallback(async () => {
    const sessionResult = await authClient.getSession();
    const user = sessionResult.data?.user;
    if (!user) {
      setAccess('signed_out');
      setCurrentEmail('');
      return;
    }

    const token = await getAuthJWT();
    if (!token) {
      setAccess('error');
      setMessage('تعذر الحصول على رمز جلسة آمن.');
      return;
    }

    const response = await fetch(`${API_BASE}/api/v1/admin/me`, {
      headers: { Authorization: `Bearer ${token}` },
    });

    if (response.status === 403) {
      setAccess('not_admin');
      setCurrentEmail(user.email ?? '');
      return;
    }
    if (!response.ok) {
      setAccess('error');
      setMessage('تعذر التحقق من صلاحيات لوحة الإدارة. تحقق من تشغيل الخادم.');
      return;
    }

    const dashboardResponse = await fetch(`${API_BASE}/api/v1/admin/dashboard`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (dashboardResponse.ok) {
      setDashboard(await dashboardResponse.json() as Record<string, unknown>);
    } else {
      setDashboard(null);
    }
    setCurrentEmail(user.email ?? '');
    setAccess('ready');
  }, []);

  useEffect(() => {
    void verifyAdmin().catch(() => {
      setAccess('error');
      setMessage('تعذر الاتصال بخدمة المصادقة.');
    });
  }, [verifyAdmin]);

  async function handleSignIn(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setMessage('');
    try {
      const result = await authClient.signIn.email({ email, password });
      if (result.error) {
        setMessage('تعذر تسجيل الدخول. تحقق من البريد الإلكتروني وكلمة المرور.');
        return;
      }
      await verifyAdmin();
    } catch {
      setMessage('تعذر الاتصال بخدمة تسجيل الدخول.');
    } finally {
      setBusy(false);
    }
  }

  async function handleSignOut() {
    await authClient.signOut();
    setAccess('signed_out');
    setCurrentEmail('');
    setDashboard(null);
  }

  if (access === 'loading') {
    return <div className="auth-screen"><div className="auth-card">جارٍ التحقق من الجلسة...</div></div>;
  }

  if (access === 'signed_out' || access === 'error') {
    return (
      <div className="auth-screen">
        <form className="auth-card" onSubmit={handleSignIn}>
          <div className="brand auth-brand"><img className="brand-mark" src="/halawin-emblem.svg" alt="" /><span className="brand-copy">HALAWIN<small>ADMIN</small></span></div>
          <p className="eyebrow">SECURE ADMINISTRATION</p>
          <h1>تسجيل دخول الإدارة</h1>
          <p className="auth-copy">استخدم حساب HALAWIN المصرّح له بالإدارة.</p>
          <label>البريد الإلكتروني</label>
          <input type="email" autoComplete="username" value={email}
            onChange={(event) => setEmail(event.target.value)} required />
          <label>كلمة المرور</label>
          <input type="password" autoComplete="current-password" value={password}
            onChange={(event) => setPassword(event.target.value)} required />
          {message && <p className="auth-error">{message}</p>}
          <button className="auth-submit" type="submit" disabled={busy}>
            {busy ? 'جارٍ التحقق...' : 'دخول آمن'}
          </button>
          <small>تتم مراجعة صلاحية المدير من الخادم، وليس من واجهة المتصفح.</small>
        </form>
      </div>
    );
  }

  if (access === 'not_admin') {
    return (
      <div className="auth-screen">
        <div className="auth-card">
          <div className="brand auth-brand"><span className="brand-mark" aria-hidden="true">H</span><span className="brand-copy">HALAWIN<small>ADMIN</small></span></div>
          <h1>لا توجد صلاحية إدارة</h1>
          <p className="auth-copy">الحساب {currentEmail} مسجل، لكنه غير مرتبط بدور إداري في المنصة.</p>
          <button className="auth-submit" onClick={handleSignOut}>تسجيل الخروج</button>
        </div>
      </div>
    );
  }

  return (
    <div className="admin-shell">
      <aside className="sidebar">
        <div className="brand"><span className="brand-mark" aria-hidden="true">H</span><span className="brand-copy">HALAWIN<small>ADMIN</small></span></div>
        <div className="admin-label">لوحة التحكم</div>
        <nav>
          {sections.map(({ label, icon: Icon }, index) => (
            <button className={index === 0 ? 'nav-item active' : 'nav-item'} key={label}>
              <Icon size={18} />
              <span>{label}</span>
            </button>
          ))}
        </nav>
        <div className="sidebar-foot"><Radio size={16} /> بيئة التأسيس</div>
      </aside>

      <main className="main">
        <header className="topbar">
          <div>
            <div className="eyebrow">HALAWIN CONTROL CENTER</div>
            <h1>لوحة الإدارة</h1>
          </div>
          <div className="admin-chip">
            <span className="status-dot" /> {currentEmail}
            <button className="logout-button" onClick={handleSignOut} title="تسجيل الخروج">
              <LogOut size={16} />
            </button>
          </div>
        </header>

        <section className="welcome">
          <div>
            <p className="eyebrow">مرحباً بك في HALAWIN</p>
            <h2>إدارة المنصة من مكان واحد</h2>
            <p>تم التحقق من جلسة الدخول والصلاحية الإدارية عبر الخادم.</p>
          </div>
          <div className="welcome-mark" aria-label="HALAWIN emblem"><img src="/halawin-emblem.svg" alt="" /></div>
        </section>

        <section className="stat-grid">
          {[
            ['المستخدمون', dashboard?.users ?? '—', 'إجمالي الحسابات المسجلة'],
            ['حركات الدفتر', Array.isArray(dashboard?.transactions) ? dashboard.transactions.reduce((sum: number, row) => sum + Number((row as Record<string, unknown>).count ?? 0), 0) : '—', 'عمليات دفتر الأستاذ المسجلة'],
            ['المسابقات النشطة', Array.isArray(dashboard?.contests) ? dashboard.contests.filter((row) => ['active','scheduled'].includes(String((row as Record<string, unknown>).status))).length : '—', 'المسابقات المنشورة والمجدولة'],
            ['الغرفة المباشرة', dashboard?.roomStatus ?? '—', 'حالة الغرفة الرسمية'],
          ].map((item) => {
            const [label, value, note] = item as [string, unknown, string];
            return (
              <article className="stat-card" key={label}>
                <span>{label}</span>
                <strong>{String(value)}</strong>
                <small>{note}</small>
              </article>
            );
          })}
        </section>

        <section className="notice">
          <ShieldCheck size={20} />
          <div>
            <strong>حالة آمنة مبدئية</strong>
            <p>لا توجد عمليات دفع حقيقية أو سحب نقدي. لن تُنفّذ تغييرات اقتصادية قبل اكتمال صلاحيات الخادم وسجل العمليات.</p>
          </div>
        </section>
      </main>
    </div>
  );
}
