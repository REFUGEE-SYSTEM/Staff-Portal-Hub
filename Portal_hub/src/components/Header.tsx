import { ShieldCheck, MapPin } from "lucide-react";

export default function Header() {
  return (
    <header className="portal-header">
      <div className="brand-lockup">
        <div className="brand-emblem"><ShieldCheck size={25} /></div>
        <div>
          <div className="brand-title">REFUGEE MANAGEMENT SYSTEM</div>
          <div className="brand-subtitle">STAFF PORTAL</div>
        </div>
      </div>
      <div className="country-mark">
        <span className="country-flag"><i /><i /><i /></span>
        UGANDA <MapPin size={14} />
      </div>
    </header>
  );
}
