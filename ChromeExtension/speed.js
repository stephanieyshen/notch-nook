// Notch Nook's 4× button asks the page to post {notchNookRate: n} to its frames. Pages can't touch
// videos inside frames from other sites (Google Drive's player is one), but this script runs inside
// every frame, so it sets the speed there and passes the message on to any frames nested inside.
(() => {
  const KEY = "notchNookRate";
  if (window === window.top) document.documentElement.dataset.notchNookSpeed = "1";

  const videos = (root, out = []) => {
    root.querySelectorAll("*").forEach((el) => {
      if (el.tagName === "VIDEO") out.push(el);
      if (el.shadowRoot) videos(el.shadowRoot, out);
    });
    return out;
  };

  window.addEventListener("message", (event) => {
    const rate = event.data && event.data[KEY];
    if (typeof rate !== "number" || rate < 0.25 || rate > 16) return;
    videos(document).forEach((v) => { v.playbackRate = rate; });
    for (let i = 0; i < window.frames.length; i++) window.frames[i].postMessage({ [KEY]: rate }, "*");
  });
})();
