export default function WelcomeBanner() {
  return (
    <section className="welcome-banner">
      <div className="welcome-content">
        <span className="welcome-label">UGANDA</span>
        <h1>Refugee Management Staff Portal</h1>
      </div>

      <div className="welcome-visual">
        <img
          className="refugee-photo"
          src="/images/uganda-refugee-registration.jpg"
          alt="Refugee assistance in Uganda"
          onError={(e) => {
            e.currentTarget.style.display = "none";
          }}
        />

        <div className="uganda-map">
          <img
            src="/uganda-map.svg"
            alt="Uganda map"
            onError={(e) => {
              e.currentTarget.style.display = "none";
            }}
          />
        </div>
      </div>
    </section>
  );
}
