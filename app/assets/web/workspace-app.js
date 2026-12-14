(function () {
  var BASE_API = '/api/localsend/v2/workspace';
  var CHUNK_SIZE = 8 * 1024 * 1024;
  var token = getQueryParam('token');

  var I18N = {
    zh: {
      brand: 'PulseDrop 双向空间',
      connecting: '正在连接…',
      connected: '实时已连接',
      reconnecting: '重连中…',
      closed: '会话已关闭',
      expired: '链接已过期',
      invalid: '链接无效或已关闭',
      pinTitle: '需要输入 PIN 密码',
      pinPlaceholder: '输入 PIN',
      unlock: '解锁',
      wrongPin: 'PIN 错误，请重试',
      tooManyPin: 'PIN 错误次数过多，已锁定',
      uploadTitle: '发送到电脑（8 MB 分片续传）',
      devicePlaceholder: '我的设备名',
      dropHint: '选择相册、任意文件或拖入文件（支持 8 MB 断点续传）',
      pickMedia: '相册照片 / 视频',
      pickFiles: '选择任意文件',
      cancel: '取消上传',
      clear: '清空',
      sendFiles: '开始发送',
      queued: '待发送',
      sending: '传输中',
      finished: '已写入电脑',
      failed: '失败',
      uploadOk: '全部文件已安全写入电脑！',
      uploadCanceled: '上传已取消',
      waitingApproval: '等待电脑端确认接收…',
      uploadDeclined: '电脑端已拒绝接收该次上传',
      sharedTitle: '电脑分享的文件',
      downloadZip: '一键打包下载 (ZIP)',
      download: '下载',
      downloadedCount: '已下载 {n} 次',
      noShared: '电脑端暂未分享文件',
      clipTitle: '实时剪贴板互传',
      clipAutoOn: '自动写入电脑剪贴板',
      clipPlaceholder: '粘贴验证码、链接或文本发送到电脑…',
      clipSend: '推送到电脑',
      clipEmpty: '暂无剪贴板消息',
      fromHost: '来自电脑',
      fromPhone: '来自手机',
      copy: '复制',
      copied: '已复制到剪贴板',
      open: '打开',
      expiresIn: '剩余 {time}',
      noExpiry: '手动关闭前有效'
    },
    en: {
      brand: 'PulseDrop Workspace',
      connecting: 'Connecting…',
      connected: 'Live Connected',
      reconnecting: 'Reconnecting…',
      closed: 'Session closed',
      expired: 'Link expired',
      invalid: 'Link invalid or closed',
      pinTitle: 'PIN Required',
      pinPlaceholder: 'Enter PIN',
      unlock: 'Unlock',
      wrongPin: 'Invalid PIN, please retry',
      tooManyPin: 'Too many incorrect PIN attempts',
      uploadTitle: 'Send to PC (8 MB Resumable)',
      devicePlaceholder: 'Device name',
      dropHint: 'Pick photos, any files, or drop here (8 MB chunked resume)',
      pickMedia: 'Photos / Videos',
      pickFiles: 'Any Files',
      cancel: 'Cancel',
      clear: 'Clear',
      sendFiles: 'Send Files',
      queued: 'Queued',
      sending: 'Uploading',
      finished: 'Saved on PC',
      failed: 'Failed',
      uploadOk: 'All files saved to PC!',
      uploadCanceled: 'Upload canceled',
      waitingApproval: 'Waiting for PC confirmation…',
      uploadDeclined: 'PC declined the upload',
      sharedTitle: 'Files from PC',
      downloadZip: 'Download all (ZIP)',
      download: 'Download',
      downloadedCount: 'Downloaded {n}x',
      noShared: 'No files shared from PC yet.',
      clipTitle: 'Live Clipboard',
      clipAutoOn: 'Auto-write PC clipboard',
      clipPlaceholder: 'Paste 2FA code, URL, or text to send to PC…',
      clipSend: 'Push to PC',
      clipEmpty: 'No clipboard messages yet.',
      fromHost: 'From PC',
      fromPhone: 'From Phone',
      copy: 'Copy',
      copied: 'Copied to clipboard',
      open: 'Open',
      expiresIn: 'Expires {time}',
      noExpiry: 'Active until closed'
    }
  };

  var state = {
    lang: (localStorage.getItem('pd_ws_lang') || ((navigator.language || '').toLowerCase().indexOf('zh') === 0 ? 'zh' : 'en')),
    theme: localStorage.getItem('pd_ws_theme') || (window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'),
    pin: getQueryParam('pin') || '',
    info: null,
    autoAcceptUploads: true,
    sharedFiles: [],
    receivedFiles: [],
    clipboardEntries: [],
    uploadQueue: [],
    batchStartTimeMs: 0,
    sseState: 'connecting',
    isBusy: false,
    canceled: false,
    activeXhr: null,
    activeFileMeta: null,
    sse: null,
    expiresAtMs: null,
    clockOffsetMs: 0,
    countdownTimer: null
  };

  var el = {
    brandTitle: document.getElementById('brand-title'),
    langBtn: document.getElementById('lang-btn'),
    themeBtn: document.getElementById('theme-btn'),
    banner: document.getElementById('status-banner'),
    hostCard: document.getElementById('host-card'),
    avatarWrap: document.getElementById('avatar-wrap'),
    hostName: document.getElementById('host-name'),
    sseBadge: document.getElementById('sse-badge'),
    expiryBadge: document.getElementById('expiry-badge'),
    pinCard: document.getElementById('pin-card'),
    pinTitle: document.getElementById('pin-title'),
    pinInput: document.getElementById('pin-input'),
    pinSubmitBtn: document.getElementById('pin-submit-btn'),
    panels: document.getElementById('workspace-panels'),
    uploadTitle: document.getElementById('upload-title'),
    senderNameInput: document.getElementById('sender-name-input'),
    dropzone: document.getElementById('dropzone'),
    dropHint: document.getElementById('drop-hint'),
    pickMediaBtn: document.getElementById('pick-media-btn'),
    pickFilesBtn: document.getElementById('pick-files-btn'),
    mediaInput: document.getElementById('media-input'),
    fileInput: document.getElementById('file-input'),
    uploadControls: document.getElementById('upload-controls'),
    uploadSummary: document.getElementById('upload-summary'),
    cancelUploadBtn: document.getElementById('cancel-upload-btn'),
    clearQueueBtn: document.getElementById('clear-queue-btn'),
    startUploadBtn: document.getElementById('start-upload-btn'),
    uploadList: document.getElementById('upload-list'),
    sharedTitle: document.getElementById('shared-title'),
    downloadZipBtn: document.getElementById('download-zip-btn'),
    sharedList: document.getElementById('shared-list'),
    clipTitle: document.getElementById('clip-title'),
    clipAutoBadge: document.getElementById('clip-auto-badge'),
    clipInput: document.getElementById('clip-input'),
    clipSendBtn: document.getElementById('clip-send-btn'),
    clipList: document.getElementById('clip-list')
  };

  function getQueryParam(name) {
    var search = location.search ? location.search.slice(1).split('&') : [];
    for (var i = 0; i < search.length; i++) {
      var parts = search[i].split('=');
      if (parts[0] === name && parts.length > 1) {
        return decodeURIComponent(parts.slice(1).join('='));
      }
    }
    return '';
  }

  function tr(key) {
    return (I18N[state.lang] && I18N[state.lang][key]) || I18N.en[key] || key;
  }

  function buildUrl(path, params) {
    var q = [];
    if (token) q.push('token=' + encodeURIComponent(token));
    if (state.pin) q.push('pin=' + encodeURIComponent(state.pin));
    if (params) {
      for (var k in params) {
        if (Object.prototype.hasOwnProperty.call(params, k) && params[k] !== null && params[k] !== undefined && params[k] !== '') {
          q.push(encodeURIComponent(k) + '=' + encodeURIComponent(params[k]));
        }
      }
    }
    return path + (q.length ? '?' + q.join('&') : '');
  }

  function safeJsonParse(text) {
    try {
      return text ? JSON.parse(text) : {};
    } catch (e) {
      return null;
    }
  }

  function applyThemeAndLang() {
    document.documentElement.setAttribute('data-theme', state.theme);
    el.langBtn.textContent = state.lang === 'zh' ? 'EN' : '中文';
    el.brandTitle.textContent = tr('brand');
    el.sseBadge.textContent = tr(state.sseState || 'connecting');
    el.pinTitle.textContent = tr('pinTitle');
    el.pinInput.placeholder = tr('pinPlaceholder');
    el.pinSubmitBtn.textContent = tr('unlock');
    el.uploadTitle.textContent = tr('uploadTitle');
    el.senderNameInput.placeholder = tr('devicePlaceholder');
    el.dropHint.textContent = tr('dropHint');
    el.pickMediaBtn.textContent = tr('pickMedia');
    el.pickFilesBtn.textContent = tr('pickFiles');
    el.cancelUploadBtn.textContent = tr('cancel');
    el.clearQueueBtn.textContent = tr('clear');
    el.startUploadBtn.textContent = tr('sendFiles');
    el.sharedTitle.textContent = tr('sharedTitle');
    el.downloadZipBtn.textContent = tr('downloadZip');
    el.clipTitle.textContent = tr('clipTitle');
    el.clipAutoBadge.textContent = tr('clipAutoOn');
    el.clipInput.placeholder = tr('clipPlaceholder');
    el.clipSendBtn.textContent = tr('clipSend');
    renderSharedList();
    renderClipboardList();
    renderUploadList();
  }

  function showBanner(type, text) {
    if (!text) {
      el.banner.className = 'banner';
      el.banner.textContent = '';
      return;
    }
    el.banner.className = 'banner show ' + type;
    el.banner.textContent = text;
  }

  function formatBytes(bytes) {
    if (bytes < 1024) return bytes + ' B';
    if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + ' KB';
    if (bytes < 1024 * 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
    return (bytes / (1024 * 1024 * 1024)).toFixed(2) + ' GB';
  }

  function formatDuration(ms) {
    if (ms <= 0) return '00:00';
    var total = Math.ceil(ms / 1000);
    var h = Math.floor(total / 3600);
    var m = Math.floor((total % 3600) / 60);
    var s = total % 60;
    var mm = (m < 10 ? '0' : '') + m;
    var ss = (s < 10 ? '0' : '') + s;
    return h > 0 ? (h + ':' + mm + ':' + ss) : (mm + ':' + ss);
  }

  function copyTextCompat(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(function () {
        showBanner('ok', tr('copied'));
      }).catch(function () {
        fallbackCopy(text);
      });
      return;
    }
    fallbackCopy(text);
  }

  function fallbackCopy(text) {
    var ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', '');
    ta.style.position = 'fixed';
    ta.style.top = '-9999px';
    document.body.appendChild(ta);
    ta.focus();
    ta.select();
    ta.setSelectionRange(0, ta.value.length);
    var copiedOk = false;
    try {
      copiedOk = document.execCommand('copy');
    } catch (e) {}
    document.body.removeChild(ta);
    if (copiedOk) {
      showBanner('ok', tr('copied'));
    }
  }

  function updateCountdown() {
    if (!state.expiresAtMs) {
      el.expiryBadge.textContent = tr('noExpiry');
      return;
    }
    var remaining = state.expiresAtMs - (Date.now() + state.clockOffsetMs);
    if (remaining <= 0) {
      el.expiryBadge.textContent = '00:00';
      lockWorkspace(tr('expired'));
      return;
    }
    el.expiryBadge.textContent = tr('expiresIn').replace('{time}', formatDuration(remaining));
  }

  function lockWorkspace(msg) {
    el.panels.style.display = 'none';
    el.pinCard.style.display = 'none';
    el.sseBadge.className = 'pill err';
    el.sseBadge.textContent = tr('closed');
    showBanner('err', msg);
    if (state.sse) {
      state.sse.close();
      state.sse = null;
    }
    if (state.countdownTimer) {
      clearInterval(state.countdownTimer);
      state.countdownTimer = null;
    }
  }

  function renderAvatar(info) {
    var alias = info.hostAlias || 'P';
    el.avatarWrap.innerHTML = '';
    if (info.avatarUrl) {
      var img = document.createElement('img');
      img.src = info.avatarUrl;
      img.className = 'avatar';
      img.onerror = function () {
        el.avatarWrap.textContent = alias.charAt(0).toUpperCase();
      };
      el.avatarWrap.appendChild(img);
    } else {
      el.avatarWrap.textContent = alias.charAt(0).toUpperCase();
    }
  }

  function fetchInfo() {
    var xhr = new XMLHttpRequest();
    xhr.open('GET', buildUrl(BASE_API + '/info'), true);
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      if (xhr.status === 401) {
        el.pinCard.style.display = 'block';
        el.panels.style.display = 'none';
        showBanner('err', tr('wrongPin'));
        return;
      }
      if (xhr.status === 429) {
        el.pinCard.style.display = 'block';
        el.panels.style.display = 'none';
        showBanner('err', tr('tooManyPin'));
        return;
      }
      if (xhr.status !== 200) {
        var err = {};
        try { err = JSON.parse(xhr.responseText || '{}'); } catch (e) {}
        lockWorkspace(err.reason === 'expired' ? tr('expired') : tr('invalid'));
        return;
      }

      var data = safeJsonParse(xhr.responseText);
      if (!data) {
        lockWorkspace(tr('invalid'));
        return;
      }
      state.info = data;
      state.autoAcceptUploads = data.autoAcceptUploads !== false;
      state.expiresAtMs = data.expiresAtMs || null;
      state.clockOffsetMs = data.serverNowMs ? (data.serverNowMs - Date.now()) : 0;

      el.hostCard.style.display = 'block';
      el.hostName.textContent = data.hostAlias || 'PulseDrop';
      renderAvatar(data);

      if (!state.countdownTimer) {
        updateCountdown();
        state.countdownTimer = setInterval(updateCountdown, 1000);
      }

      if (data.locked) {
        el.pinCard.style.display = 'block';
        el.panels.style.display = 'none';
        return;
      }

      el.pinCard.style.display = 'none';
      el.panels.style.display = 'flex';
      showBanner('', '');

      el.clipAutoBadge.style.display = data.autoCopyClipboard ? 'inline-flex' : 'none';
      state.sharedFiles = data.sharedFiles || [];
      state.receivedFiles = data.receivedFiles || [];
      state.clipboardEntries = data.clipboardEntries || [];
      renderSharedList();
      renderClipboardList();
      connectSse();
    };
    xhr.send();
  }

  function connectSse() {
    if (state.sse) {
      state.sse.close();
      state.sse = null;
    }
    if (!window.EventSource) return;

    state.sseState = 'connecting';
    el.sseBadge.className = 'pill warn';
    el.sseBadge.textContent = tr('connecting');

    var es = new EventSource(buildUrl(BASE_API + '/events'));
    state.sse = es;

    es.onopen = function () {
      state.sseState = 'connected';
      el.sseBadge.className = 'pill ok';
      el.sseBadge.textContent = tr('connected');
    };

    es.addEventListener('init', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        state.autoAcceptUploads = d.autoAcceptUploads !== false;
        state.sharedFiles = d.sharedFiles || [];
        state.receivedFiles = d.receivedFiles || [];
        state.clipboardEntries = d.clipboardEntries || [];
        el.clipAutoBadge.style.display = d.autoCopyClipboard ? 'inline-flex' : 'none';
        renderSharedList();
        renderClipboardList();
      } catch (e) {}
    });

    es.addEventListener('shared_updated', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        state.sharedFiles = d.sharedFiles || [];
        renderSharedList();
      } catch (e) {}
    });

    es.addEventListener('received_updated', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        state.receivedFiles = d.receivedFiles || [];
      } catch (e) {}
    });

    es.addEventListener('clients_updated', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        if (state.info && typeof d.connectedCount === 'number') {
          state.info.connectedCount = d.connectedCount;
        }
      } catch (e) {}
    });

    es.addEventListener('clipboard_updated', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        state.clipboardEntries = d.clipboardEntries || [];
        renderClipboardList();
      } catch (e) {}
    });

    es.addEventListener('session_closed', function () {
      state.sseState = 'closed';
      lockWorkspace(tr('closed'));
    });

    es.onerror = function () {
      if (state.sse) {
        state.sseState = 'reconnecting';
        el.sseBadge.className = 'pill warn';
        el.sseBadge.textContent = tr('reconnecting');
      }
    };
  }

  function renderSharedList() {
    el.sharedList.innerHTML = '';
    if (!state.sharedFiles || state.sharedFiles.length === 0) {
      el.downloadZipBtn.style.display = 'none';
      var empty = document.createElement('div');
      empty.className = 'muted-empty';
      empty.textContent = tr('noShared');
      el.sharedList.appendChild(empty);
      return;
    }

    el.downloadZipBtn.style.display = state.sharedFiles.length > 0 ? 'inline-flex' : 'none';
    el.downloadZipBtn.href = buildUrl(BASE_API + '/download-zip');

    for (var i = 0; i < state.sharedFiles.length; i++) {
      var item = state.sharedFiles[i];
      var row = document.createElement('div');
      row.className = 'item-row';

      var top = document.createElement('div');
      top.className = 'item-top';

      var nameEl = document.createElement('div');
      nameEl.className = 'item-name';
      nameEl.textContent = item.fileName;

      var dlBtn = document.createElement('a');
      dlBtn.className = 'btn btn-sm';
      dlBtn.textContent = tr('download');
      dlBtn.href = buildUrl(BASE_API + '/download', { fileId: item.id });

      top.appendChild(nameEl);
      top.appendChild(dlBtn);
      row.appendChild(top);

      var meta = document.createElement('div');
      meta.className = 'item-meta';
      var countText = item.downloadCount > 0 ? ' · ' + tr('downloadedCount').replace('{n}', item.downloadCount) : '';
      meta.textContent = formatBytes(item.size) + countText;
      row.appendChild(meta);

      el.sharedList.appendChild(row);
    }
  }

  function renderClipboardList() {
    el.clipList.innerHTML = '';
    if (!state.clipboardEntries || state.clipboardEntries.length === 0) {
      var empty = document.createElement('div');
      empty.className = 'muted-empty';
      empty.textContent = tr('clipEmpty');
      el.clipList.appendChild(empty);
      return;
    }

    for (var i = 0; i < state.clipboardEntries.length; i++) {
      var entry = state.clipboardEntries[i];
      var row = document.createElement('div');
      row.className = 'item-row';

      var top = document.createElement('div');
      top.className = 'item-top';

      var meta = document.createElement('div');
      meta.className = 'item-meta';
      var dirLabel = entry.fromHost ? tr('fromHost') : tr('fromPhone');
      var timeStr = new Date(entry.timestampMs).toLocaleTimeString();
      meta.textContent = dirLabel + ' · ' + (entry.senderLabel || '') + ' · ' + timeStr;

      var btns = document.createElement('div');
      btns.className = 'btn-row';

      var trimmedClip = (entry.text || '').trim();
      if (entry.isLink && /^https?:\/\//i.test(trimmedClip)) {
        var openA = document.createElement('a');
        openA.className = 'btn btn-outline btn-sm';
        openA.href = trimmedClip;
        openA.target = '_blank';
        openA.rel = 'noopener noreferrer';
        openA.textContent = tr('open');
        btns.appendChild(openA);
      }

      var copyBtn = document.createElement('button');
      copyBtn.type = 'button';
      copyBtn.className = 'btn btn-outline btn-sm';
      copyBtn.textContent = tr('copy');
      (function (txt) {
        copyBtn.onclick = function () { copyTextCompat(txt); };
      })(entry.text);
      btns.appendChild(copyBtn);

      top.appendChild(meta);
      top.appendChild(btns);
      row.appendChild(top);

      var p = document.createElement('p');
      p.className = 'clip-text';
      p.textContent = entry.text;
      row.appendChild(p);

      el.clipList.appendChild(row);
    }
  }

  function sendClipboard() {
    var text = el.clipInput.value;
    if (!text || !text.trim()) return;

    var xhr = new XMLHttpRequest();
    xhr.open('POST', buildUrl(BASE_API + '/clipboard'), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      if (xhr.status === 200) {
        el.clipInput.value = '';
        var res = JSON.parse(xhr.responseText);
        if (res.entry) {
          state.clipboardEntries.unshift(res.entry);
          renderClipboardList();
        }
      } else {
        showBanner('err', 'Error (' + xhr.status + ')');
      }
    };
    xhr.send(JSON.stringify({
      senderName: el.senderNameInput.value.trim(),
      text: text
    }));
  }

  function addUploadFiles(fileList) {
    if (state.isBusy || !fileList) return;
    for (var i = 0; i < fileList.length; i++) {
      state.uploadQueue.push({
        id: 'u_' + Date.now() + '_' + i + '_' + Math.random().toString(36).slice(2, 6),
        file: fileList[i],
        status: 'queue',
        loaded: 0
      });
    }
    renderUploadList();
  }

  function renderUploadList() {
    el.uploadList.innerHTML = '';
    if (state.uploadQueue.length === 0) {
      el.uploadControls.style.display = 'none';
      return;
    }
    el.uploadControls.style.display = 'flex';
    el.cancelUploadBtn.style.display = state.isBusy ? 'inline-flex' : 'none';
    el.clearQueueBtn.disabled = state.isBusy;
    el.startUploadBtn.disabled = state.isBusy;

    var totalBytes = 0;
    for (var i = 0; i < state.uploadQueue.length; i++) {
      var item = state.uploadQueue[i];
      totalBytes += item.file.size;

      var row = document.createElement('div');
      row.className = 'item-row';

      var top = document.createElement('div');
      top.className = 'item-top';

      var nameEl = document.createElement('div');
      nameEl.className = 'item-name';
      nameEl.textContent = item.file.name;

      var statusText = tr(item.status);
      if (item.status === 'sending') {
        var pct = item.file.size > 0 ? Math.round((item.loaded / item.file.size) * 100) : 100;
        var batchLoaded = 0;
        for (var j = 0; j < state.uploadQueue.length; j++) {
          var q = state.uploadQueue[j];
          if (q.status === 'finished') batchLoaded += q.file.size;
          else if (q.status === 'sending') batchLoaded += (q.loaded || 0);
        }
        var elapsedSec = state.batchStartTimeMs > 0 ? Math.max(0.1, (Date.now() - state.batchStartTimeMs) / 1000) : 1;
        var speedStr = formatBytes(Math.round(batchLoaded / elapsedSec)) + '/s';
        statusText = tr('sending') + ' ' + pct + '% · ' + speedStr;
      }

      var right = document.createElement('div');
      right.className = 'item-meta';
      right.textContent = formatBytes(item.file.size) + ' · ' + statusText;

      top.appendChild(nameEl);
      top.appendChild(right);
      row.appendChild(top);

      if (item.status === 'sending' || item.status === 'finished') {
        var track = document.createElement('div');
        track.className = 'progress-track';
        var fill = document.createElement('div');
        fill.className = 'progress-fill';
        var ratio = item.status === 'finished' ? 100 : (item.file.size > 0 ? Math.min(100, (item.loaded / item.file.size) * 100) : 100);
        fill.style.width = ratio + '%';
        track.appendChild(fill);
        row.appendChild(track);
      }

      el.uploadList.appendChild(row);
    }

    el.uploadSummary.textContent = state.uploadQueue.length + ' · ' + formatBytes(totalBytes);
  }

  function startUploads() {
    if (state.isBusy || state.uploadQueue.length === 0) return;
    state.isBusy = true;
    state.canceled = false;
    state.batchStartTimeMs = Date.now();
    renderUploadList();
    if (!state.autoAcceptUploads) {
      showBanner('warn', tr('waitingApproval'));
    }

    var xhr = new XMLHttpRequest();
    state.activeXhr = xhr;
    xhr.open('POST', buildUrl(BASE_API + '/upload/init'), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      state.activeXhr = null;
      if (state.canceled) {
        finishUploadBatch('warn', tr('uploadCanceled'));
        return;
      }
      if (xhr.status !== 200) {
        var errJson = safeJsonParse(xhr.responseText);
        if (xhr.status === 403 && errJson && errJson.reason === 'rejected') {
          finishUploadBatch('err', tr('uploadDeclined'));
          return;
        }
        finishUploadBatch('err', 'Init failed (' + xhr.status + ')');
        return;
      }
      var res = safeJsonParse(xhr.responseText);
      if (!res || !res.files) {
        finishUploadBatch('err', tr('failed'));
        return;
      }
      if (!state.autoAcceptUploads) {
        showBanner('', '');
      }
      var tokens = res.files || {};
      var chunkSize = res.chunkSize || CHUNK_SIZE;
      var serverIds = Object.keys(tokens);
      for (var i = 0; i < state.uploadQueue.length && i < serverIds.length; i++) {
        state.uploadQueue[i].serverId = serverIds[i];
        state.uploadQueue[i].fileToken = tokens[serverIds[i]];
      }
      uploadFileAt(0, chunkSize);
    };
    xhr.send(JSON.stringify({
      senderName: el.senderNameInput.value.trim(),
      files: state.uploadQueue.map(function (it) {
        return { fileName: it.file.name, size: it.file.size };
      })
    }));
  }

  function uploadFileAt(index, chunkSize) {
    if (state.canceled) {
      finishUploadBatch('warn', tr('uploadCanceled'));
      return;
    }
    if (index >= state.uploadQueue.length) {
      state.uploadQueue = [];
      finishUploadBatch('ok', tr('uploadOk'));
      return;
    }

    var item = state.uploadQueue[index];
    item.status = 'sending';
    item.loaded = 0;
    state.activeFileMeta = { fileId: item.serverId, fileToken: item.fileToken };
    renderUploadList();

    uploadChunkWithResume(item, 0, chunkSize, 0, function (ok) {
      if (!ok) {
        item.status = 'failed';
        finishUploadBatch('err', tr('failed'));
        return;
      }
      finalizeChunkedFile(item, function (finOk) {
        if (!finOk) {
          item.status = 'failed';
          finishUploadBatch('err', tr('failed'));
          return;
        }
        item.status = 'finished';
        item.loaded = item.file.size;
        renderUploadList();
        uploadFileAt(index + 1, chunkSize);
      });
    });
  }

  function uploadChunkWithResume(item, offset, chunkSize, retries, done) {
    if (state.canceled) { done(false); return; }
    if (offset >= item.file.size) { done(true); return; }

    var end = Math.min(offset + chunkSize, item.file.size);
    var slice = item.file.slice(offset, end);

    var xhr = new XMLHttpRequest();
    state.activeXhr = xhr;
    xhr.open('POST', buildUrl(BASE_API + '/upload/chunk', {
      fileId: item.serverId,
      fileToken: item.fileToken,
      offset: offset
    }), true);
    xhr.setRequestHeader('Content-Type', 'application/octet-stream');

    xhr.upload.onprogress = function (evt) {
      if (!evt.lengthComputable) return;
      item.loaded = offset + evt.loaded;
      renderUploadList();
    };

    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      state.activeXhr = null;
      if (state.canceled) { done(false); return; }

      if (xhr.status === 200) {
        var res = safeJsonParse(xhr.responseText) || {};
        var nextOffset = typeof res.receivedBytes === 'number' ? res.receivedBytes : end;
        item.loaded = nextOffset;
        renderUploadList();
        uploadChunkWithResume(item, nextOffset, chunkSize, 0, done);
        return;
      }

      if (xhr.status === 409 && retries < 3) {
        try {
          var conflict = JSON.parse(xhr.responseText || '{}');
          if (typeof conflict.receivedBytes === 'number') {
            uploadChunkWithResume(item, conflict.receivedBytes, chunkSize, retries + 1, done);
            return;
          }
        } catch (e) {}
      }

      if (retries < 3) {
        queryStatusAndResume(item, chunkSize, retries + 1, done);
        return;
      }
      done(false);
    };
    xhr.send(slice);
  }

  function queryStatusAndResume(item, chunkSize, retries, done) {
    setTimeout(function () {
      if (state.canceled) { done(false); return; }
      var sxhr = new XMLHttpRequest();
      sxhr.open('GET', buildUrl(BASE_API + '/upload/status', {
        fileId: item.serverId,
        fileToken: item.fileToken
      }), true);
      sxhr.onreadystatechange = function () {
        if (sxhr.readyState !== 4) return;
        if (sxhr.status === 200) {
          var d = safeJsonParse(sxhr.responseText) || {};
          uploadChunkWithResume(item, d.receivedBytes || 0, chunkSize, retries, done);
        } else {
          done(false);
        }
      };
      sxhr.send();
    }, 600);
  }

  function finalizeChunkedFile(item, done) {
    var xhr = new XMLHttpRequest();
    state.activeXhr = xhr;
    xhr.open('POST', buildUrl(BASE_API + '/upload/finish', {
      fileId: item.serverId,
      fileToken: item.fileToken
    }), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      state.activeXhr = null;
      done(xhr.status === 200);
    };
    xhr.send('{}');
  }

  function cancelUploads() {
    if (!state.isBusy) return;
    state.canceled = true;
    if (state.activeXhr) {
      state.activeXhr.abort();
      state.activeXhr = null;
    }
    if (state.activeFileMeta) {
      var ax = new XMLHttpRequest();
      ax.open('POST', buildUrl(BASE_API + '/upload/abort', state.activeFileMeta), true);
      ax.send();
      state.activeFileMeta = null;
    }
    finishUploadBatch('warn', tr('uploadCanceled'));
  }

  function finishUploadBatch(bannerType, message) {
    state.isBusy = false;
    state.activeFileMeta = null;
    renderUploadList();
    showBanner(bannerType, message);
  }

  // Bind UI events
  el.langBtn.addEventListener('click', function () {
    state.lang = state.lang === 'zh' ? 'en' : 'zh';
    localStorage.setItem('pd_ws_lang', state.lang);
    applyThemeAndLang();
  });

  el.themeBtn.addEventListener('click', function () {
    state.theme = state.theme === 'dark' ? 'light' : 'dark';
    localStorage.setItem('pd_ws_theme', state.theme);
    applyThemeAndLang();
  });

  el.pinSubmitBtn.addEventListener('click', function () {
    state.pin = el.pinInput.value.trim();
    fetchInfo();
  });

  el.pinInput.addEventListener('keydown', function (e) {
    if (e.key === 'Enter' || e.keyCode === 13) {
      state.pin = el.pinInput.value.trim();
      fetchInfo();
    }
  });

  el.pickMediaBtn.addEventListener('click', function (e) {
    e.stopPropagation();
    if (!state.isBusy) el.mediaInput.click();
  });

  el.pickFilesBtn.addEventListener('click', function (e) {
    e.stopPropagation();
    if (!state.isBusy) el.fileInput.click();
  });

  el.mediaInput.addEventListener('change', function () {
    addUploadFiles(el.mediaInput.files);
    el.mediaInput.value = '';
  });

  el.fileInput.addEventListener('change', function () {
    addUploadFiles(el.fileInput.files);
    el.fileInput.value = '';
  });

  ['dragenter', 'dragover'].forEach(function (evtName) {
    el.dropzone.addEventListener(evtName, function (e) {
      e.preventDefault();
      e.stopPropagation();
      if (!state.isBusy) el.dropzone.classList.add('dragover');
    });
  });

  ['dragleave', 'drop'].forEach(function (evtName) {
    el.dropzone.addEventListener(evtName, function (e) {
      e.preventDefault();
      e.stopPropagation();
      el.dropzone.classList.remove('dragover');
    });
  });

  el.dropzone.addEventListener('drop', function (e) {
    if (!state.isBusy && e.dataTransfer && e.dataTransfer.files) {
      addUploadFiles(e.dataTransfer.files);
    }
  });

  el.clearQueueBtn.addEventListener('click', function () {
    if (!state.isBusy) {
      state.uploadQueue = [];
      renderUploadList();
    }
  });

  el.startUploadBtn.addEventListener('click', startUploads);
  el.cancelUploadBtn.addEventListener('click', cancelUploads);
  el.clipSendBtn.addEventListener('click', sendClipboard);

  applyThemeAndLang();
  if (!token) {
    lockWorkspace(tr('invalid'));
  } else {
    fetchInfo();
  }
})();
