// The generated API and the handbook share a setting, even under a Pages subpath.
(() => {
  const system = matchMedia("(prefers-color-scheme: dark)");
  const key = "sersir:paper";
  let choice;
  try { choice = localStorage.getItem(key); } catch { /* Storage is optional. */ }

  function apply() {
    const dark = choice ? choice === "slate" : system.matches;
    document.body.dataset.mdColorScheme = dark ? "slate" : "default";
  }
  apply();
  system.addEventListener("change", apply);
  document.addEventListener("click", event => {
    if (!event.target.closest(".tone")) return;
    choice = document.body.dataset.mdColorScheme === "slate" ? "default" : "slate";
    apply();
    try { localStorage.setItem(key, choice); } catch { /* Keep this page usable. */ }
  });
})();
