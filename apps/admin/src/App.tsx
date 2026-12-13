import { Activity, AudioLines, Gift, LayoutDashboard, Radio, Settings, ShieldCheck, Users, Wallet } from 'lucide-react';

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

export default function App() {
  return (
    <div className="admin-shell">
      <aside className="sidebar">
        <div className="brand">HALAWIN <span>ADMIN</span></div>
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
          <div className="admin-chip"><span className="status-dot" /> وضع التطوير</div>
        </header>

        <section className="welcome">
          <div>
            <p className="eyebrow">مرحباً بك في HALAWIN</p>
            <h2>إدارة المنصة من مكان واحد</h2>
            <p>هذه هي الواجهة الأولية. ستُفعّل الأقسام بعد ربط المصادقة والخادم وقاعدة البيانات.</p>
          </div>
          <div className="welcome-mark">H</div>
        </section>

        <section className="stat-grid">
          {[
            ['المستخدمون', '—', 'بانتظار ربط قاعدة البيانات'],
            ['حركة المحفظة', '—', 'دفتر الحسابات غير مفعّل بعد'],
            ['المكافآت', '—', 'لم تُنشأ قواعد المكافآت بعد'],
            ['الغرفة المباشرة', 'مغلقة', 'الإعداد المعتمد للإطلاق الأول'],
          ].map(([label, value, note]) => (
            <article className="stat-card" key={label}>
              <span>{label}</span>
              <strong>{value}</strong>
              <small>{note}</small>
            </article>
          ))}
        </section>

        <section className="notice">
          <ShieldCheck size={20} />
          <div>
            <strong>حالة آمنة مبدئية</strong>
            <p>لا توجد عمليات دفع حقيقية أو سحب نقدي. لن تُنفّذ تغييرات اقتصادية قبل بناء صلاحيات الخادم وسجل العمليات.</p>
          </div>
        </section>
      </main>
    </div>
  );
}
