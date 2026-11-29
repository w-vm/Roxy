/* Roxy: Google sign-in + cloud sync (Firebase). Fill in firebase-config.js to enable. */
(function () {
  var BASE = 'https://www.gstatic.com/firebasejs/10.12.5/';
  var cfg = window.ROXY_FIREBASE;
  var subs = [], last = null, ready = null, auth = null, db = null, fb = null;
  function configured() { return !!(cfg && cfg.apiKey && cfg.projectId); }
  function load(src) {
    return new Promise(function (res, rej) {
      var el = document.createElement('script');
      el.src = src; el.onload = res; el.onerror = function () { rej(new Error('NETWORK')); };
      document.head.appendChild(el);
    });
  }
  function wrap(u) {
    if (!u) return null;
    var n = u.displayName || (u.email || '').split('@')[0] || 'R';
    return { uid: u.uid, email: u.email || '', name: u.displayName || '', photo: u.photoURL || '', initial: n.charAt(0).toUpperCase() };
  }
  function init() {
    if (ready) return ready;
    if (!configured()) { ready = Promise.reject(new Error('NOT_CONFIGURED')); ready.catch(function () {}); return ready; }
    ready = load(BASE + 'firebase-app-compat.js')
      .then(function () { return load(BASE + 'firebase-auth-compat.js'); })
      .then(function () { return load(BASE + 'firebase-firestore-compat.js'); })
      .then(function () {
        fb = window.firebase; fb.initializeApp(cfg); auth = fb.auth(); db = fb.firestore();
        auth.onAuthStateChanged(function (u) { last = wrap(u); subs.forEach(function (f) { f(last); }); });
      });
    ready.catch(function () {});
    return ready;
  }
  function native() { return window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.FirebaseAuthentication; }
  window.RoxyAuth = {
    configured: configured,
    onChange: function (f) { subs.push(f); if (last) f(last); if (configured()) init(); },
    signIn: function () {
      return init().then(function () {
        var P = native();
        if (P) return P.signInWithGoogle({ skipNativeAuth: true }).then(function (r) {
          var c = r.credential || {};
          return auth.signInWithCredential(fb.auth.GoogleAuthProvider.credential(c.idToken, c.accessToken));
        });
        return auth.signInWithPopup(new fb.auth.GoogleAuthProvider());
      });
    },
    signOut: function () {
      return init().then(function () { var P = native(); if (P) P.signOut().catch(function () {}); return auth.signOut(); });
    },
    save: function (rec) {
      return init().then(function () {
        if (!auth.currentUser) return;
        return db.collection('users').doc(auth.currentUser.uid).set({ ts: rec.ts, data: JSON.stringify(rec.data) });
      });
    },
    load: function () {
      return init().then(function () {
        if (!auth.currentUser) return null;
        return db.collection('users').doc(auth.currentUser.uid).get().then(function (d) {
          if (!d.exists) return null;
          var v = d.data(); return { ts: v.ts || 0, data: JSON.parse(v.data || '{}') };
        });
      });
    },
    explain: function (e) {
      var c = (e && (e.code || e.message)) || '';
      if (c === 'NOT_CONFIGURED') return "Google sign-in isn't connected yet. Paste your Firebase settings into firebase-config.js.";
      if (c === 'NETWORK') return 'Could not reach Google. Check your connection and try again.';
      if (c.indexOf('popup-closed') >= 0 || c.indexOf('cancelled') >= 0) return '';
      if (c.indexOf('popup-blocked') >= 0) return 'The sign-in window was blocked. Allow pop-ups for this site and try again.';
      if (c.indexOf('unauthorized-domain') >= 0) return "Add this site's domain in Firebase, Authentication, Settings, Authorized domains.";
      if (c.indexOf('operation-not-supported') >= 0 || c.indexOf('web-storage-unsupported') >= 0) return 'Google sign-in inside the installed app needs the native Google plugin. It works in Safari at the web link.';
      return String((e && e.message) || c || 'Sign-in failed.');
    }
  };
})();
