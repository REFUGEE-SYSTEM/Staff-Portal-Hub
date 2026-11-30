import { ShieldCheck, UserCircle } from "lucide-react";

export default function Header() {
  return (
    <header className="header">
      <div className="brand">
        <div className="brand-logo">
          <ShieldCheck size={27} />
        </div>
        <div>
          <h2>REFUGEE MANAGEMENT</h2>
          <span>STAFF PORTAL</span>
        </div>
      </div>

      <div className="header-profile">
        <UserCircle size={27} />
      </div>
    </header>
  );
}
