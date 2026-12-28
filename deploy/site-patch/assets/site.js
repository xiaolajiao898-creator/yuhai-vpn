// 宇海官网脚本：认系统、问最新版本、复制、邀请码。没有第三方依赖。
(function () {
  'use strict';
  var API = 'https://api.yhvpn.io';
  var doc = document, ua = navigator.userAgent || '';
  var apple = /iPhone|iPod|iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
  var os = /Android/i.test(ua) ? 'android' : /Windows NT/i.test(ua) ? 'windows' : apple ? 'ios' : '';
  if (os) doc.documentElement.setAttribute('data-os', os);
  if (os === 'ios') doc.querySelectorAll('[data-ios]').forEach(function (el) { el.hidden = false; });

  // ---------- 最新版本：版本号、大小、日期、校验码和下载地址都现问，问不到就明说 ----------
  function each(selector, fn) { Array.prototype.forEach.call(doc.querySelectorAll(selector), fn); }
  function fill(platform, name, text) {
    each('[data-release="' + platform + '"] [data-' + name + ']', function (el) { el.textContent = text; });
  }
  ['android', 'windows'].forEach(function (platform) {
    if (!doc.querySelector('[data-dl="' + platform + '"]')) return;
    fetch(API + '/v1/app/latest?platform=' + platform, { credentials: 'omit' })
      .then(function (res) { return res.ok ? res.json() : null; })
      .then(function (body) {
        var d = body && body.data;
        if (!d || !d.version) throw new Error('none');
        // 只认本站的地址，别的一律走固定入口。
        var own = /^(?:https:\/\/yhvpn\.io)?\/download\/[\w./-]+$/.test(d.url || '');
        if (own) each('[data-dl="' + platform + '"]', function (a) { a.href = d.url; });
        // 156 和更早的安卓包装好后是另一个名字，要告诉人去哪儿找；新版出来以后这句自己消失。
        if (platform === 'android') each('[data-old-android]', function (el) { el.hidden = !(d.build > 0 && d.build <= 156); });
        fill(platform, 'version', d.version + (d.build ? '（' + d.build + '）' : ''));
        fill(platform, 'size', d.size > 0 ? (d.size / 1048576).toFixed(1) + ' MB' : '—');
        var day = new Date(d.released_at);
        fill(platform, 'date', isNaN(day) ? '—' : day.getFullYear() + ' 年 ' + (day.getMonth() + 1) + ' 月 ' + day.getDate() + ' 日');
        var known = /^[0-9a-f]{64}$/i.test(d.sha256 || '');
        fill(platform, 'sha', known ? d.sha256.toLowerCase() : '这一版还没有公布');
        each('[data-release="' + platform + '"] [data-copy]', function (b) { b.hidden = !known; });
      })
      .catch(function () {
        ['version', 'size', 'date'].forEach(function (n) { fill(platform, n, '—'); });
        fill(platform, 'sha', '现在读不到，刷新页面再看');
      });
  });

  // ---------- 复制 ----------
  function copyText(button, text, source, after) {
    var old = button.textContent;
    function done() {
      button.textContent = '已复制';
      if (after) after();
      setTimeout(function () { button.textContent = old; }, 1600);
    }
    function select() {
      var range = doc.createRange(), sel = window.getSelection();
      range.selectNodeContents(source);
      sel.removeAllRanges();
      sel.addRange(range);
    }
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(done, select);
    else select();
  }
  each('[data-copy]', function (button) {
    button.addEventListener('click', function () {
      var el = doc.getElementById(button.getAttribute('data-copy'));
      if (el) copyText(button, el.textContent.trim(), el);
    });
  });

  // ---------- 菜单：点了别处就收起来 ----------
  var menu = doc.querySelector('.menu');
  if (menu) {
    doc.addEventListener('click', function (e) { if (menu.open && (!menu.contains(e.target) || e.target.closest('a'))) menu.open = false; });
    doc.addEventListener('keydown', function (e) { if (e.key === 'Escape' && menu.open) { menu.open = false; menu.querySelector('summary').focus(); } });
  }

  // ---------- 邀请页：从地址里读邀请码；用户点了按钮才复制 ----------
  var codeEl = doc.getElementById('invite-code');
  if (codeEl) {
    var code = (location.pathname.split('/').filter(Boolean)[1] || '').toUpperCase();
    if (/^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{4,12}$/.test(code)) {
      codeEl.textContent = code;
      each('[data-invite-ok]', function (el) { el.hidden = false; });
      each('[data-invite-none]', function (el) { el.hidden = true; });
      var link = doc.getElementById('invite-register');
      if (link) link.href = '/register/?code=' + encodeURIComponent(code);
    }
  }
})();
