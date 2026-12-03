const applyBoldHeadings = () => {
  document.querySelectorAll("body *").forEach((element) => {
    if (element.children.length === 0) {
      const text = element.textContent.trim().toUpperCase();

      if (text === "APPLICATIONS" || text === "DASHBOARDS") {
        element.style.setProperty("font-weight", "900", "important");
        element.style.setProperty("color", "#123b80", "important");
      }
    }
  });
};

applyBoldHeadings();

const observer = new MutationObserver(applyBoldHeadings);
observer.observe(document.body, {
  childList: true,
  subtree: true
});
