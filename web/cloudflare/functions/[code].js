export async function onRequest(context) {
  const { params, next } = context;
  const rawCode = (params.code || '').trim();

  // Strictly match 5-digit room codes.
  // Any other path (e.g. sw.js, manifest.json, favicon.png, badges/*) passes through to static assets.
  if (!/^\d{5}$/.test(rawCode)) {
    return next();
  }

  const code = rawCode;
  const title = `دعوة إلى اجتماع القرآن • ${code}`;
  const desc = 'اضغط للانضمام إلى اجتماع فيديو: واحد يتلو والجميع يتابع في المصحف. Tap to join a video meeting and recite the Quran together.';
  const appSchemeUrl = `natlu://maglis/${code}`;
  const playStoreUrl = 'https://play.google.com/store/apps/details?id=com.recitequran.app';
  const appStoreUrl = 'https://apps.apple.com/app/id6806614841';
  const webAppUrl = `https://natlu.pages.dev/#/${code}`;
  
  // Telegram-style Android Intent URI: forces native app launch or falls back to Play Store
  const androidIntentUrl = `intent://maglis/${code}#Intent;scheme=natlu;package=com.recitequran.app;S.browser_fallback_url=https%3A%2F%2Fplay.google.com%2Fstore%2Fapps%2Fdetails%3Fid%3Dcom.recitequran.app;end`;

  const html = `<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
  <meta name="theme-color" content="#0b5cff">
  <meta name="theme-color" media="(prefers-color-scheme: dark)" content="#000000">
  <title>${title}</title>
  
  <!-- Open Graph / WhatsApp / Telegram Preview Cards (1200x630) -->
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="اجتماع القرآن — Quran Meeting">
  <meta property="og:title" content="${title}">
  <meta property="og:description" content="${desc}">
  <meta property="og:image" content="https://natlu.pages.dev/meeting-preview.png">
  <meta property="og:image:secure_url" content="https://natlu.pages.dev/meeting-preview.png">
  <meta property="og:image:type" content="image/png">
  <meta property="og:image:width" content="1200">
  <meta property="og:image:height" content="630">
  <meta property="og:image:alt" content="انضم إلى الاجتماع — Join the Quran meeting">
  <meta property="og:url" content="https://natlu.pages.dev/${code}">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="${title}">
  <meta name="twitter:description" content="${desc}">
  <meta name="twitter:image" content="https://natlu.pages.dev/meeting-preview.png">
  <link rel="image_src" href="https://natlu.pages.dev/meeting-preview.png">

  <!-- Favicons -->
  <link rel="icon" type="image/png" sizes="192x192" href="/icons/Icon-192.png">
  <link rel="icon" type="image/png" href="/icons/favicon.png">
  <link rel="shortcut icon" href="/icons/favicon.png">
  <link rel="apple-touch-icon" href="/icons/apple-touch-icon.png">

  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
  <link href="https://fonts.googleapis.com/css2?family=Onest:wght@100..900&family=Vazirmatn:wght@100..900&display=swap" rel="stylesheet">

  <style>
    /* The colours of the app: lib/ui/zoom/zoom_palette.dart. */
    :root {
      --bg: #f5f5f7;
      --card-bg: #fff;
      --card-border: #e5e5ea;
      --card-shadow: 0 24px 48px -12px rgba(10, 30, 82, 0.12);

      --text-hero: #111;
      --text-muted: #6e6e73;
      --ayah-color: #6e6e73;

      --code-bg: #f5f5f7;
      --code-border: #e5e5ea;
      --code-hover-bg: #ececf0;
      --code-hover-border: #d1d1d6;
      --digit-bg: #fff;
      --digit-border: #d1d1d6;
      --digit-color: #0b5cff;

      --primary: #0b5cff;
      --primary-active: #083fae;
      --primary-soft: rgba(11, 92, 255, 0.08);
      --primary-line: rgba(11, 92, 255, 0.18);
      --primary-shadow: 0 8px 20px -4px rgba(11, 92, 255, 0.30);
      --btn-primary-top: #2b73ff;
      --btn-primary-bottom: #0b5cff;
      --btn-primary-hover-top: #4a8fff;
      --btn-primary-hover-bottom: #2b73ff;
      --on-primary: #fff;
      --icon-bg: #fff;

      --btn-web-bg: #fff;
      --btn-web-border: #d1d1d6;
      --btn-web-text: #111;
      --btn-web-hover: #f5f5f7;
      --btn-web-active: #e5e5ea;
      --btn-web-icon: #0b5cff;
      --toast-bg: #111;
      --toast-fg: #fff;
      --glow-top: rgba(11, 92, 255, 0.08);
      --glow-bottom: rgba(18, 190, 112, 0.06);
    }

    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #000;
        --card-bg: #161618;
        --card-border: #2c2c2e;
        --card-shadow: 0 28px 56px -16px rgba(0, 0, 0, 0.60);

        --text-hero: #fff;
        --text-muted: #8e8e93;
        --ayah-color: #8e8e93;

        --code-bg: #0e0e10;
        --code-border: #2c2c2e;
        --code-hover-bg: #1c1c1f;
        --code-hover-border: #3a3a3c;
        --digit-bg: #1c1c1f;
        --digit-border: #3a3a3c;
        --digit-color: #4a8fff;

        --primary: #4a8fff;
        --primary-active: #0a4fd9;
        --primary-soft: rgba(74, 143, 255, 0.12);
        --primary-line: rgba(74, 143, 255, 0.28);
        --icon-bg: #1c1c1f;

        --btn-web-bg: #161618;
        --btn-web-border: #3a3a3c;
        --btn-web-text: #fff;
        --btn-web-hover: #1c1c1f;
        --btn-web-active: #2c2c2e;
        --btn-web-icon: #4a8fff;
        --toast-bg: #fff;
        --toast-fg: #111;
        --glow-top: rgba(11, 92, 255, 0.16);
        --glow-bottom: rgba(18, 190, 112, 0.08);
      }
    }

    * {
      box-sizing: border-box;
      margin: 0;
      padding: 0;
      -webkit-tap-highlight-color: transparent;
    }

    body {
      background-color: var(--bg);
      background-image: 
        radial-gradient(50% 40% at 50% 0%, var(--glow-top) 0%, transparent 100%),
        radial-gradient(40% 30% at 50% 100%, var(--glow-bottom) 0%, transparent 100%);
      color: var(--text-hero);
      min-height: 100vh;
      min-height: 100dvh;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      padding: 24px 16px;
      font-family: "Onest", "Vazirmatn", -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      text-align: center;
    }

    /* Floating Join Card */
    .meet-card {
      background: var(--card-bg);
      border: 1px solid var(--card-border);
      border-radius: 28px;
      padding: 32px 24px 28px;
      max-width: 380px;
      width: 100%;
      box-shadow: var(--card-shadow);
      display: flex;
      flex-direction: column;
      align-items: center;
      position: relative;
    }

    /* 1. Top Ayah (NO BRACKETS — Clean, Serene, Centered) */
    .ayah-text {
      font-size: 13.5px;
      font-weight: 600;
      color: var(--ayah-color);
      line-height: 1.5;
      margin-bottom: 20px;
      letter-spacing: 0.1px;
    }

    /* 2. Logo & App Identity (Centered Brand Block) */
    .app-brand {
      display: flex;
      flex-direction: column;
      align-items: center;
      margin-bottom: 16px;
    }

    .app-icon {
      width: 58px;
      height: 58px;
      border-radius: 16px;
      background: var(--icon-bg);
      border: 1.5px solid var(--card-border);
      object-fit: cover;
      box-shadow: 0 4px 14px rgba(0, 0, 0, 0.06);
      margin-bottom: 8px;
    }

    .app-name-ar {
      font-family: "Onest", "Vazirmatn", sans-serif;
      font-size: 17px;
      font-weight: 800;
      color: var(--text-hero);
      line-height: 1.2;
    }

    /* Live meeting chip — mirrors the in-app Meeting lobby language */
    .meeting-badge {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      background: var(--primary-soft);
      border: 1px solid var(--primary-line);
      color: var(--primary);
      font-family: "Onest", "Vazirmatn", sans-serif;
      font-size: 11.5px;
      font-weight: 800;
      padding: 5px 12px;
      border-radius: 999px;
      margin-bottom: 12px;
    }

    .meeting-badge svg {
      width: 14px;
      height: 14px;
      fill: currentColor;
    }

    .app-name-en {
      font-size: 12px;
      font-weight: 700;
      color: var(--text-muted);
      letter-spacing: 0.3px;
      margin-top: 2px;
    }

    /* 3. Room Title */
    .room-title {
      font-family: "Onest", "Vazirmatn", sans-serif;
      font-size: 21px;
      font-weight: 800;
      color: var(--text-hero);
      margin-bottom: 20px;
      letter-spacing: -0.2px;
      line-height: 1.3;
    }

    /* 4. Segmented 5-Digit Room Code */
    .code-container {
      width: 100%;
      display: flex;
      flex-direction: column;
      align-items: center;
      margin-bottom: 22px;
    }

    .code-pill {
      background: var(--code-bg);
      border: 1px solid var(--code-border);
      border-radius: 16px;
      padding: 6px 10px;
      display: inline-flex;
      align-items: center;
      gap: 7px;
      direction: ltr;
      cursor: pointer;
      transition: all 0.15s ease;
    }

    .code-pill:hover {
      background: var(--code-hover-bg);
      border-color: var(--code-hover-border);
      transform: translateY(-1px);
    }

    .code-pill:active {
      transform: scale(0.98);
    }

    .digit {
      width: 44px;
      height: 50px;
      display: flex;
      align-items: center;
      justify-content: center;
      background: var(--digit-bg);
      border: 1.5px solid var(--digit-border);
      border-radius: 11px;
      font-family: "Onest", monospace;
      font-size: 25px;
      font-weight: 800;
      color: var(--digit-color);
      box-shadow: 0 1px 3px rgba(10, 30, 82, 0.05);
      user-select: all;
    }

    .copy-hint {
      margin-top: 6px;
      font-size: 11px;
      font-weight: 600;
      color: var(--text-muted);
      display: inline-flex;
      align-items: center;
      gap: 4px;
      cursor: pointer;
      opacity: 0.85;
      transition: opacity 0.15s ease;
    }

    .copy-hint:hover {
      opacity: 1;
      color: var(--primary);
    }

    .copy-hint svg {
      width: 12px;
      height: 12px;
      fill: currentColor;
    }

    /* 5. Modern Action Buttons */
    .actions-box {
      width: 100%;
      display: flex;
      flex-direction: column;
      gap: 10px;
      margin-bottom: 20px;
    }

    /* Primary: Open in App */
    .btn-primary {
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 8px;
      width: 100%;
      height: 52px;
      background: linear-gradient(180deg, var(--btn-primary-top) 0%, var(--btn-primary-bottom) 100%);
      color: var(--on-primary);
      font-family: "Onest", "Vazirmatn", sans-serif;
      font-size: 16px;
      font-weight: 800;
      text-decoration: none;
      border-radius: 15px;
      border: none;
      box-shadow: var(--primary-shadow);
      cursor: pointer;
      transition: all 0.15s ease;
    }

    .btn-primary:hover {
      background: linear-gradient(180deg, var(--btn-primary-hover-top) 0%, var(--btn-primary-hover-bottom) 100%);
      transform: translateY(-1px);
    }

    .btn-primary:active {
      transform: scale(0.985);
      background: var(--primary-active);
    }

    .btn-primary svg {
      width: 19px;
      height: 19px;
      fill: currentColor;
    }

    /* Secondary: Continue on Web */
    .btn-secondary {
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 8px;
      width: 100%;
      height: 52px;
      background: var(--btn-web-bg);
      color: var(--btn-web-text);
      font-family: "Onest", "Vazirmatn", sans-serif;
      font-size: 15px;
      font-weight: 700;
      text-decoration: none;
      border-radius: 15px;
      border: 1.5px solid var(--btn-web-border);
      cursor: pointer;
      transition: all 0.15s ease;
    }

    .btn-secondary:hover {
      background: var(--btn-web-hover);
      border-color: #8e8e93;
      transform: translateY(-1px);
    }

    .btn-secondary:active {
      transform: scale(0.985);
      background: var(--btn-web-active);
    }

    .btn-secondary svg {
      width: 18px;
      height: 18px;
      fill: var(--btn-web-icon);
    }

    /* 6. Store Badges (Google Play LEFT, App Store RIGHT) */
    .store-badges {
      width: 100%;
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 12px;
      direction: ltr; /* Keeps Google Play strictly on LEFT, App Store strictly on RIGHT */
    }

    .badge-link {
      flex: 1;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      text-decoration: none;
      transition: transform 0.12s ease, opacity 0.15s ease;
    }

    .badge-link:hover {
      opacity: 0.92;
      transform: translateY(-1px);
    }

    .badge-link:active {
      transform: scale(0.97);
    }

    .badge-link img {
      height: 40px;
      width: 100%;
      max-width: 148px;
      object-fit: contain;
      display: block;
      filter: drop-shadow(0 2px 4px rgba(0, 0, 0, 0.08));
    }

    /* Toast Notification for Copy */
    .toast {
      position: fixed;
      bottom: 24px;
      background: var(--toast-bg);
      color: var(--toast-fg);
      padding: 10px 20px;
      border-radius: 20px;
      font-size: 13.5px;
      font-weight: 700;
      box-shadow: 0 8px 24px rgba(0, 0, 0, 0.18);
      opacity: 0;
      pointer-events: none;
      transform: translateY(12px);
      transition: opacity 0.2s ease, transform 0.2s ease;
      z-index: 99;
    }

    .toast.show {
      opacity: 1;
      transform: translateY(0);
    }
  </style>
</head>
<body>

  <div class="meet-card">
    <!-- 1. Top Ayah (NO BRACKETS) -->
    <div class="ayah-text">و ما اسالكم عليه من اجر ان اجري الا على رب العالمين</div>

    <!-- 2. Logo & App Branding (Clean Stacked) -->
    <div class="app-brand">
      <img src="/icons/app_icon.png" alt="Quran Meeting" class="app-icon">
      <div class="app-name-ar">اجتماع القرآن</div>
      <div class="app-name-en">Quran Meeting</div>
    </div>

    <!-- 3. Room Title -->
    <div class="meeting-badge">
      <svg viewBox="0 0 24 24"><path d="M17 10.5V7c0-.55-.45-1-1-1H4c-.55 0-1 .45-1 1v10c0 .55.45 1 1 1h12c.55 0 1-.45 1-1v-3.5l4 4v-11l-4 4z"/></svg>
      <span>اجتماع فيديو مباشر</span>
    </div>
    <div class="room-title">أنت مدعو إلى اجتماع القرآن</div>

    <!-- 4. Segmented 5-Digit Room Code -->
    <div class="code-container">
      <div class="code-pill" onclick="copyCode()" title="المس للنسخ">
        <span class="digit">${code[0]}</span>
        <span class="digit">${code[1]}</span>
        <span class="digit">${code[2]}</span>
        <span class="digit">${code[3]}</span>
        <span class="digit">${code[4]}</span>
      </div>
      <div class="copy-hint" onclick="copyCode()">
        <svg viewBox="0 0 24 24"><path d="M16 1H4c-1.1 0-2 .9-2 2v14h2V3h12V1zm3 4H8c-1.1 0-2 .9-2 2v14c0 1.1.9 2 2 2h11c1.1 0 2-.9 2-2V7c0-1.1-.9-2-2-2zm0 16H8V7h11v14z"/></svg>
        <span>المس للنسخ • Tap to copy</span>
      </div>
    </div>

    <!-- 5. Modern Action Buttons -->
    <div class="actions-box">
      <!-- Primary: Open in App -->
      <a href="#" onclick="openApp(); return false;" class="btn-primary">
        <svg viewBox="0 0 24 24">
          <path d="M17 1.01L7 1c-1.1 0-2 .9-2 2v18c0 1.1.9 2 2 2h10c1.1 0 2-.9 2-2V3c0-1.1-.9-1.99-2-1.99zM17 19H7V5h10v14z"/>
        </svg>
        <span>فتح في التطبيق</span>
      </a>

      <!-- Secondary: Continue on Web (Matching form factor) -->
      <a href="${webAppUrl}" class="btn-secondary">
        <svg viewBox="0 0 24 24">
          <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm-1 17.93c-3.95-.49-7-3.85-7-7.93 0-.62.08-1.21.21-1.79L9 15v1c0 1.1.9 2 2 2v1.93zm6.9-2.54c-.26-.81-1-1.39-1.9-1.39h-1v-3c0-.55-.45-1-1-1H8v-2h2c.55 0 1-.45 1-1V7h2c1.1 0 2-.9 2-2v-.41c2.93 1.19 5 4.06 5 7.41 0 2.08-.8 3.97-2.1 5.39z"/>
        </svg>
        <span>المتابعة عبر الويب</span>
      </a>
    </div>

    <!-- 6. Store Badges: Google Play on LEFT, App Store on RIGHT -->
    <div class="store-badges">
      <a href="${playStoreUrl}" target="_blank" class="badge-link">
        <img src="/badges/google_play.svg" alt="Google Play">
      </a>
      <a href="${appStoreUrl}" target="_blank" class="badge-link">
        <img src="/badges/app_store.svg" alt="App Store">
      </a>
    </div>
  </div>

  <div id="toast" class="toast">تم نسخ الرمز ${code} • Copied</div>

  <script>
    const isAndroid = /android/i.test(navigator.userAgent);
    const targetUrl = isAndroid ? "${androidIntentUrl}" : "${appSchemeUrl}";

    function openApp() {
      window.location.href = targetUrl;
    }

    let toastTimer = null;

    function showCopiedToast() {
      const toast = document.getElementById('toast');
      if (!toast) return;
      toast.classList.add('show');
      if (toastTimer) clearTimeout(toastTimer);
      toastTimer = setTimeout(() => toast.classList.remove('show'), 2000);
    }

    function fallbackCopyText(text) {
      const textarea = document.createElement('textarea');
      textarea.value = text;
      textarea.setAttribute('readonly', '');
      textarea.style.position = 'fixed';
      textarea.style.top = '-9999px';
      textarea.style.left = '-9999px';
      textarea.style.fontSize = '16px';
      document.body.appendChild(textarea);
      let copied = false;
      try {
        textarea.select();
        textarea.setSelectionRange(0, text.length);
        copied = document.execCommand('copy');
      } catch (_) {
        copied = false;
      } finally {
        document.body.removeChild(textarea);
      }
      return copied;
    }

    function copyCode() {
      const codeText = "${code}";
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(codeText)
          .then(showCopiedToast)
          .catch(() => {
            if (fallbackCopyText(codeText)) showCopiedToast();
          });
      } else if (fallbackCopyText(codeText)) {
        showCopiedToast();
      }
    }
  </script>
</body>
</html>`;

  return new Response(html, {
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'public, max-age=60',
    },
  });
}
