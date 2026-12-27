(function () {
  var BASE_API = '/api/localsend/v2/web-receive';
  var CHUNK_SIZE = 8 * 1024 * 1024;
  var MAX_CONCURRENT_FILES = 2;
  var token = getQueryParam('token');
  var isZh = ((navigator.language || '').toLowerCase().indexOf('zh') === 0);

  var state = {
    info: null,
    i18n: {},
    files: [], // { id, file, status, loaded, error, lastUiUpdateMs, _dom }
    isBusy: false,
    canceled: false,
    activeSessionId: null,
    activeXhrs: [],
    batchStartTimeMs: 0,
    lastOverallUiMs: 0,
    expiresAtMs: null,
    clockOffsetMs: 0,
    countdownTimer: null,
    theme: null
  };

  var el = {
    pageTitle: document.getElementById('page-title'),
    themeBtn: document.getElementById('theme-btn'),
    receiverCard: document.getElementById('receiver-card'),
    avatarWrap: document.getElementById('avatar-wrap'),
    receiverTitle: document.getElementById('receiver-title'),
    usesBadge: document.getElementById('uses-badge'),
    expiryBadge: document.getElementById('expiry-badge'),
    statusBanner: document.getElementById('status-banner'),
    mainPanels: document.getElementById('main-panels'),
    metaGrid: document.getElementById('meta-grid'),
    senderNameLabel: document.getElementById('sender-name-label'),
    senderNameInput: document.getElementById('sender-name-input'),
    pinField: document.getElementById('pin-field'),
    pinLabel: document.getElementById('pin-label'),
    pinInput: document.getElementById('pin-input'),
    dropzone: document.getElementById('dropzone'),
    dropHint: document.getElementById('drop-hint'),
    selectFilesBtn: document.getElementById('select-files-btn'),
    fileInput: document.getElementById('file-input'),
    selectedSection: document.getElementById('selected-section'),
    selectedFilesTitle: document.getElementById('selected-files-title'),
    clearFilesBtn: document.getElementById('clear-files-btn'),
    fileList: document.getElementById('file-list'),
    overallProgress: document.getElementById('overall-progress'),
    overallLabel: document.getElementById('overall-label'),
    overallSpeed: document.getElementById('overall-speed'),
    overallFill: document.getElementById('overall-fill'),
    totalSummary: document.getElementById('total-summary'),
    cancelUploadBtn: document.getElementById('cancel-upload-btn'),
    retryFailedBtn: document.getElementById('retry-failed-btn'),
    sendFilesBtn: document.getElementById('send-files-btn'),
    messageTitle: document.getElementById('message-title'),
    messageInput: document.getElementById('message-input'),
    sendMessageBtn: document.getElementById('send-message-btn')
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

  function initTheme() {
    var stored = null;
    try {
      stored = localStorage.getItem('pd_theme') || localStorage.getItem('pd_ws_theme');
    } catch (e) {}
    var prefersDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
    state.theme = stored || (prefersDark ? 'dark' : 'light');
    if (stored) {
      document.documentElement.setAttribute('data-theme', stored);
    }
    if (el.themeBtn) {
      el.themeBtn.addEventListener('click', function () {
        state.theme = state.theme === 'dark' ? 'light' : 'dark';
        document.documentElement.setAttribute('data-theme', state.theme);
        try {
          localStorage.setItem('pd_theme', state.theme);
          localStorage.setItem('pd_ws_theme', state.theme);
        } catch (e) {}
      });
    }
  }

  function buildUrl(path, params) {
    var query = [];
    if (token) {
      query.push('token=' + encodeURIComponent(token));
    }
    if (params) {
      for (var key in params) {
        if (Object.prototype.hasOwnProperty.call(params, key) && params[key] !== null && params[key] !== undefined && params[key] !== '') {
          query.push(encodeURIComponent(key) + '=' + encodeURIComponent(params[key]));
        }
      }
    }
    return path + (query.length > 0 ? '?' + query.join('&') : '');
  }

  function showBanner(type, text) {
    if (!text) {
      el.statusBanner.className = 'banner';
      el.statusBanner.textContent = '';
      return;
    }
    el.statusBanner.className = 'banner show ' + type;
    el.statusBanner.textContent = text;
  }

  function formatBytes(bytes) {
    if (bytes < 1024) return bytes + ' B';
    if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + ' KB';
    if (bytes < 1024 * 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
    return (bytes / (1024 * 1024 * 1024)).toFixed(2) + ' GB';
  }

  function formatDuration(ms) {
    if (ms <= 0) return '00:00';
    var totalSeconds = Math.ceil(ms / 1000);
    var hours = Math.floor(totalSeconds / 3600);
    var minutes = Math.floor((totalSeconds % 3600) / 60);
    var seconds = totalSeconds % 60;
    var mm = (minutes < 10 ? '0' : '') + minutes;
    var ss = (seconds < 10 ? '0' : '') + seconds;
    return hours > 0 ? (hours + ':' + mm + ':' + ss) : (mm + ':' + ss);
  }

  function t(key, fallback) {
    return (state.i18n && state.i18n[key]) ? state.i18n[key] : (fallback || key);
  }

  function safeJsonParse(text) {
    try {
      return text ? JSON.parse(text) : {};
    } catch (e) {
      return null;
    }
  }

  function lockInterface(reasonMessage, keepBanner) {
    el.mainPanels.classList.add('is-hidden');
    if (!keepBanner) {
      showBanner('error', reasonMessage);
    }
    if (state.countdownTimer) {
      clearInterval(state.countdownTimer);
      state.countdownTimer = null;
    }
  }

  function applyI18n() {
    el.pageTitle.textContent = t('title', 'PulseDrop');
    el.receiverTitle.textContent = t('sendTo', state.info.receiverAlias || 'PulseDrop');
    el.usesBadge.textContent = t('usesStatus', '');
    el.senderNameLabel.textContent = t('senderNameLabel', 'Your name');
    el.senderNameInput.placeholder = t('senderNamePlaceholder', 'Browser / Device');
    el.pinLabel.textContent = t('pinLabel', 'PIN');
    el.pinInput.placeholder = t('pinPlaceholder', 'Enter PIN');
    el.dropHint.textContent = t('dropHint', 'Drag and drop files here, or click to select');
    el.selectFilesBtn.textContent = t('selectFiles', 'Select files');
    el.selectedFilesTitle.textContent = t('selectedFiles', 'Selected files');
    el.clearFilesBtn.textContent = t('clearAll', 'Clear');
    el.sendFilesBtn.textContent = t('sendFiles', 'Send files');
    el.cancelUploadBtn.textContent = t('cancel', 'Cancel');
    if (el.retryFailedBtn) {
      el.retryFailedBtn.textContent = t('retryFailed', isZh ? '仅重试失败项' : 'Retry failed');
    }
    el.messageTitle.textContent = t('sendMessageTitle', 'Send text message');
    el.messageInput.placeholder = t('messagePlaceholder', 'Type a message...');
    el.sendMessageBtn.textContent = t('sendMessage', 'Send text');
  }

  function renderAvatar(info) {
    el.avatarWrap.innerHTML = '';
    var alias = info.receiverAlias || 'P';
    if (info.avatarUrl) {
      var img = document.createElement('img');
      img.src = info.avatarUrl;
      img.alt = alias;
      img.addEventListener('error', function () {
        renderAvatarPlaceholder(alias);
      });
      el.avatarWrap.appendChild(img);
    } else {
      renderAvatarPlaceholder(alias);
    }
  }

  function renderAvatarPlaceholder(alias) {
    el.avatarWrap.innerHTML = '';
    var div = document.createElement('div');
    div.className = 'avatar-placeholder';
    div.textContent = alias.charAt(0).toUpperCase();
    el.avatarWrap.appendChild(div);
  }

  function updateCountdown() {
    if (!state.expiresAtMs) {
      el.expiryBadge.textContent = t('noExpiry', 'No expiry');
      return;
    }
    var remaining = state.expiresAtMs - (Date.now() + state.clockOffsetMs);
    if (remaining <= 0) {
      el.expiryBadge.textContent = '00:00';
      if (!state.isBusy) {
        lockInterface(t('expiredError', 'This link has expired.'));
      }
      return;
    }
    el.expiryBadge.textContent = t('expiresIn', 'Expires in {time}').replace('{time}', formatDuration(remaining));
  }

  function fetchInfo(isRefresh, keepSuccessBanner) {
    var xhr = new XMLHttpRequest();
    xhr.open('GET', buildUrl(BASE_API + '/info'), true);
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      if (xhr.status === 200) {
        var info = safeJsonParse(xhr.responseText);
        if (!info) {
          lockInterface(t('invalidLinkError', 'This link is invalid or has been closed.'));
          return;
        }
        state.info = info;
        state.i18n = info.i18n || {};
        state.expiresAtMs = info.expiresAtMs || null;
        state.clockOffsetMs = info.serverNowMs ? (info.serverNowMs - Date.now()) : 0;

        el.receiverCard.classList.remove('is-hidden');
        el.mainPanels.classList.remove('is-hidden');
        renderAvatar(info);
        applyI18n();

        if (info.requirePin) {
          el.pinField.classList.remove('is-hidden');
          el.metaGrid.className = 'field-grid two-cols';
        } else {
          el.pinField.classList.add('is-hidden');
          el.metaGrid.className = 'field-grid';
        }

        updateCountdown();
        if (!state.countdownTimer) {
          state.countdownTimer = setInterval(updateCountdown, 1000);
        }
        if (!isRefresh) {
          showBanner('', '');
        }
        renderFileList();
        return;
      }

      var err = {};
      try {
        err = JSON.parse(xhr.responseText || '{}');
      } catch (e) {}
      var msg = err.reason === 'expired'
        ? t('expiredError', 'This link has expired.')
        : (err.reason === 'consumed'
          ? t('consumedError', 'This link has reached its usage limit.')
          : t('invalidLinkError', 'This link is invalid or has been closed.'));
      lockInterface(msg, keepSuccessBanner === true && err.reason === 'consumed');
    };
    xhr.send();
  }

  function addFiles(fileList) {
    if (state.isBusy || !fileList || fileList.length === 0) return;
    for (var i = 0; i < fileList.length; i++) {
      var f = fileList[i];
      var id = 'f_' + Date.now() + '_' + Math.random().toString(36).slice(2, 8) + '_' + i;
      state.files.push({
        id: id,
        file: f,
        status: 'queue',
        loaded: 0,
        error: null,
        lastUiUpdateMs: 0,
        _dom: null
      });
    }
    renderFileList();
  }

  function removeFile(id) {
    if (state.isBusy) return;
    state.files = state.files.filter(function (item) {
      return item.id !== id;
    });
    renderFileList();
  }

  function hasFailedFiles() {
    for (var i = 0; i < state.files.length; i++) {
      if (state.files[i].status === 'failed') return true;
    }
    return false;
  }

  function hasPendingOrFailedFiles() {
    for (var i = 0; i < state.files.length; i++) {
      if (state.files[i].status !== 'finished') return true;
    }
    return false;
  }

  function updateFileRowDom(item, force) {
    if (!item || !item._dom) return;
    var now = Date.now();
    if (!force && item.lastUiUpdateMs && (now - item.lastUiUpdateMs) < 80) {
      return;
    }
    item.lastUiUpdateMs = now;

    if (item.status === 'sending') {
      var pct = item.file.size > 0 ? Math.round((item.loaded / item.file.size) * 100) : 100;
      item._dom.statusEl.textContent = t('sending', 'Sending') + ' ' + pct + '%';
    } else if (item.status === 'finished') {
      item._dom.statusEl.textContent = t('finished', 'Finished');
    } else if (item.status === 'failed') {
      item._dom.statusEl.textContent = t('failed', 'Failed');
    } else {
      item._dom.statusEl.textContent = t('queue', 'Queued');
    }

    if (item._dom.removeBtn) {
      if (!state.isBusy && item.status !== 'sending') {
        item._dom.removeBtn.classList.remove('is-hidden');
      } else {
        item._dom.removeBtn.classList.add('is-hidden');
      }
    }

    var showBar = item.status === 'sending' || item.status === 'finished';
    if (showBar) {
      item._dom.trackEl.classList.remove('is-hidden');
      var ratio = item.status === 'finished' ? 100 : (item.file.size > 0 ? Math.min(100, (item.loaded / item.file.size) * 100) : 100);
      item._dom.fillEl.style.width = ratio + '%';
    } else {
      item._dom.trackEl.classList.add('is-hidden');
    }
  }

  function updateOverallProgressDom(force) {
    var now = Date.now();
    if (!force && state.lastOverallUiMs && (now - state.lastOverallUiMs) < 80) {
      return;
    }
    state.lastOverallUiMs = now;

    var totalBytes = 0;
    var overallLoaded = 0;
    for (var i = 0; i < state.files.length; i++) {
      var q = state.files[i];
      totalBytes += q.file.size;
      if (q.status === 'finished') {
        overallLoaded += q.file.size;
      } else if (q.status === 'sending') {
        overallLoaded += Math.min(q.file.size, q.loaded || 0);
      }
    }

    var pct = totalBytes > 0 ? Math.min(100, Math.round((overallLoaded / totalBytes) * 100)) : 100;
    var elapsedSec = state.batchStartTimeMs > 0 ? Math.max(0.1, (now - state.batchStartTimeMs) / 1000) : 0.1;
    var speed = overallLoaded / elapsedSec;
    el.overallLabel.textContent = pct + '% (' + formatBytes(overallLoaded) + ' / ' + formatBytes(totalBytes) + ')';
    el.overallSpeed.textContent = formatBytes(speed) + '/s';
    el.overallFill.style.width = pct + '%';
  }

  function updateActionButtons() {
    if (el.retryFailedBtn) {
      if (!state.isBusy && hasFailedFiles()) {
        el.retryFailedBtn.classList.remove('is-hidden');
      } else {
        el.retryFailedBtn.classList.add('is-hidden');
      }
    }
    el.sendFilesBtn.disabled = state.isBusy || !hasPendingOrFailedFiles();
  }

  function renderFileList() {
    el.fileList.innerHTML = '';
    if (state.files.length === 0) {
      el.selectedSection.classList.add('is-hidden');
      el.totalSummary.textContent = '';
      updateActionButtons();
      return;
    }

    el.selectedSection.classList.remove('is-hidden');
    var totalBytes = 0;
    for (var i = 0; i < state.files.length; i++) {
      var item = state.files[i];
      totalBytes += item.file.size;

      var row = document.createElement('div');
      row.className = 'file-row';

      var top = document.createElement('div');
      top.className = 'file-row-top';

      var nameSpan = document.createElement('span');
      nameSpan.className = 'file-name';
      nameSpan.textContent = item.file.name;

      var meta = document.createElement('div');
      meta.className = 'file-meta';

      var sizeSpan = document.createElement('span');
      sizeSpan.textContent = formatBytes(item.file.size);
      meta.appendChild(sizeSpan);

      var statusSpan = document.createElement('span');
      meta.appendChild(statusSpan);

      var removeBtn = document.createElement('button');
      removeBtn.type = 'button';
      removeBtn.className = 'btn btn-outline btn-sm';
      removeBtn.textContent = '×';
      (function (fileId) {
        removeBtn.addEventListener('click', function () {
          removeFile(fileId);
        });
      })(item.id);
      meta.appendChild(removeBtn);

      top.appendChild(nameSpan);
      top.appendChild(meta);
      row.appendChild(top);

      var track = document.createElement('div');
      track.className = 'progress-track is-hidden';
      var fill = document.createElement('div');
      fill.className = 'progress-fill';
      track.appendChild(fill);
      row.appendChild(track);

      item._dom = {
        row: row,
        statusEl: statusSpan,
        removeBtn: removeBtn,
        trackEl: track,
        fillEl: fill
      };
      updateFileRowDom(item, true);

      el.fileList.appendChild(row);
    }

    el.totalSummary.textContent = state.files.length + ' · ' + formatBytes(totalBytes);
    updateActionButtons();
  }

  function setBusy(busy) {
    state.isBusy = busy;
    el.dropzone.className = busy ? 'dropzone disabled' : 'dropzone';
    el.clearFilesBtn.disabled = busy;
    el.sendMessageBtn.disabled = busy;
    if (busy) {
      el.cancelUploadBtn.classList.remove('is-hidden');
    } else {
      el.cancelUploadBtn.classList.add('is-hidden');
    }
    for (var i = 0; i < state.files.length; i++) {
      updateFileRowDom(state.files[i], true);
    }
    updateActionButtons();
  }

  function trackXhr(xhr) {
    state.activeXhrs.push(xhr);
  }

  function untrackXhr(xhr) {
    var idx = state.activeXhrs.indexOf(xhr);
    if (idx >= 0) {
      state.activeXhrs.splice(idx, 1);
    }
  }

  function handlePrepareFailure(xhr) {
    var body = {};
    try {
      body = JSON.parse(xhr.responseText || '{}');
    } catch (e) {}

    if (xhr.status === 401) {
      showBanner('error', t('invalidPin', 'Invalid PIN.'));
      el.pinInput.focus();
      return;
    }
    if (xhr.status === 429) {
      showBanner('error', t('tooManyAttempts', 'Too many incorrect PIN attempts.'));
      return;
    }
    if (xhr.status === 403) {
      if (body.reason === 'expired') {
        lockInterface(t('expiredError', 'This link has expired.'));
      } else if (body.reason === 'consumed') {
        lockInterface(t('consumedError', 'This link has reached its usage limit.'));
      } else if (body.reason === 'rejected') {
        showBanner('warn', t('rejected', 'Transfer request was declined by receiver.'));
      } else {
        lockInterface(t('invalidLinkError', 'This link is invalid or has been closed.'));
      }
      return;
    }
    showBanner('error', t('uploadFailed', 'Upload failed') + ' (' + xhr.status + ')');
  }

  function sendFiles(retryFailedOnly) {
    if (state.isBusy) return;
    if (state.files.length === 0) {
      showBanner('warn', t('noFilesSelected', 'Please select at least one file.'));
      return;
    }

    var pendingItems = [];
    for (var i = 0; i < state.files.length; i++) {
      var it = state.files[i];
      if (it.status === 'finished') {
        continue;
      }
      if (retryFailedOnly && it.status !== 'failed') {
        continue;
      }
      it.status = 'queue';
      it.loaded = 0;
      it.error = null;
      pendingItems.push(it);
    }

    if (pendingItems.length === 0) {
      return;
    }

    state.canceled = false;
    state.activeSessionId = null;
    state.batchStartTimeMs = Date.now();
    state.lastOverallUiMs = 0;

    setBusy(true);
    showBanner('warn', t('waitingConfirmation', 'Waiting for receiver confirmation...'));

    var payload = {
      senderName: el.senderNameInput.value.trim(),
      files: pendingItems.map(function (item) {
        return {
          id: item.id,
          fileName: item.file.name,
          size: item.file.size
        };
      })
    };

    var pin = el.pinInput.value.trim();
    var xhr = new XMLHttpRequest();
    trackXhr(xhr);
    xhr.open('POST', buildUrl(BASE_API + '/prepare-upload', pin ? { pin: pin } : null), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      untrackXhr(xhr);

      if (state.canceled) {
        setBusy(false);
        showBanner('warn', t('canceled', 'Upload canceled.'));
        return;
      }

      if (xhr.status !== 200) {
        setBusy(false);
        handlePrepareFailure(xhr);
        return;
      }

      var data = safeJsonParse(xhr.responseText);
      if (!data || !data.sessionId || !data.files) {
        setBusy(false);
        showBanner('error', t('uploadFailed', 'Upload failed'));
        return;
      }
      state.activeSessionId = data.sessionId;
      runUploadWorkers(pendingItems, data.sessionId, data.files);
    };
    xhr.send(JSON.stringify(payload));
  }

  function runUploadWorkers(items, sessionId, fileTokens) {
    var cursor = 0;
    var activeWorkers = 0;
    var anyFailed = false;
    var lastErrorStatus = 0;
    var concurrency = Math.min(MAX_CONCURRENT_FILES, items.length);

    el.overallProgress.className = 'overall-progress show';
    showBanner('warn', t('uploading', 'Uploading files...'));
    updateOverallProgressDom(true);

    function checkDone() {
      if (activeWorkers > 0) return;
      state.activeXhrs = [];
      if (state.canceled) {
        setBusy(false);
        el.overallProgress.className = 'overall-progress';
        showBanner('warn', t('canceled', 'Upload canceled.'));
        return;
      }
      if (anyFailed) {
        setBusy(false);
        el.overallProgress.className = 'overall-progress';
        var suffix = lastErrorStatus ? (' (' + lastErrorStatus + ')') : '';
        showBanner('error', t('uploadFailed', 'Upload failed') + suffix);
        return;
      }
      state.files = [];
      state.activeSessionId = null;
      setBusy(false);
      el.overallProgress.className = 'overall-progress';
      showBanner('success', t('uploadSuccess', 'All files sent successfully.'));
      renderFileList();
      fetchInfo(true, true);
    }

    function next() {
      if (state.canceled || cursor >= items.length) {
        checkDone();
        return;
      }

      var item = items[cursor++];
      var fileToken = fileTokens[item.id];
      activeWorkers++;
      item.status = 'sending';
      item.loaded = 0;
      updateFileRowDom(item, true);

      uploadChunkWithResume(item, sessionId, fileToken, 0, 0, function (ok, errStatus) {
        if (!ok) {
          item.status = 'failed';
          anyFailed = true;
          if (errStatus) lastErrorStatus = errStatus;
          updateFileRowDom(item, true);
          updateOverallProgressDom(true);
          activeWorkers--;
          next();
          return;
        }
        finalizeFile(item, sessionId, fileToken, function (finOk, finStatus) {
          if (!finOk) {
            item.status = 'failed';
            anyFailed = true;
            if (finStatus) lastErrorStatus = finStatus;
          } else {
            item.status = 'finished';
            item.loaded = item.file.size;
          }
          updateFileRowDom(item, true);
          updateOverallProgressDom(true);
          activeWorkers--;
          next();
        });
      });
    }

    for (var w = 0; w < concurrency; w++) {
      next();
    }
  }

  function uploadChunkWithResume(item, sessionId, fileToken, offset, retries, done) {
    if (state.canceled) { done(false, 0); return; }
    if (offset >= item.file.size) { done(true, 0); return; }

    var end = Math.min(offset + CHUNK_SIZE, item.file.size);
    var slice = item.file.slice(offset, end);

    var xhr = new XMLHttpRequest();
    trackXhr(xhr);
    xhr.open('POST', buildUrl(BASE_API + '/upload-chunk', {
      sessionId: sessionId,
      fileId: item.id,
      fileToken: fileToken,
      offset: offset
    }), true);
    xhr.setRequestHeader('Content-Type', 'application/octet-stream');

    xhr.upload.onprogress = function (evt) {
      if (!evt.lengthComputable) return;
      item.loaded = offset + evt.loaded;
      updateFileRowDom(item, false);
      updateOverallProgressDom(false);
    };

    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      untrackXhr(xhr);

      if (state.canceled) { done(false, 0); return; }

      if (xhr.status === 200) {
        var res = safeJsonParse(xhr.responseText) || {};
        var nextOffset = typeof res.receivedBytes === 'number' ? res.receivedBytes : end;
        item.loaded = nextOffset;
        updateFileRowDom(item, true);
        updateOverallProgressDom(false);
        uploadChunkWithResume(item, sessionId, fileToken, nextOffset, 0, done);
        return;
      }

      if (xhr.status === 409 && retries < 3) {
        var conflict = safeJsonParse(xhr.responseText);
        if (conflict && typeof conflict.receivedBytes === 'number') {
          uploadChunkWithResume(item, sessionId, fileToken, conflict.receivedBytes, retries + 1, done);
          return;
        }
      }

      if (retries < 3) {
        setTimeout(function () {
          if (state.canceled) { done(false, 0); return; }
          var sxhr = new XMLHttpRequest();
          trackXhr(sxhr);
          sxhr.open('GET', buildUrl(BASE_API + '/upload-status', {
            sessionId: sessionId,
            fileId: item.id,
            fileToken: fileToken
          }), true);
          sxhr.onreadystatechange = function () {
            if (sxhr.readyState !== 4) return;
            untrackXhr(sxhr);
            if (state.canceled) { done(false, 0); return; }
            if (sxhr.status === 200) {
              var st = safeJsonParse(sxhr.responseText) || {};
              uploadChunkWithResume(item, sessionId, fileToken, st.receivedBytes || 0, retries + 1, done);
            } else {
              done(false, sxhr.status);
            }
          };
          sxhr.send();
        }, 600);
        return;
      }

      done(false, xhr.status);
    };

    xhr.send(slice);
  }

  function finalizeFile(item, sessionId, fileToken, done) {
    var xhr = new XMLHttpRequest();
    trackXhr(xhr);
    xhr.open('POST', buildUrl(BASE_API + '/upload-finish', {
      sessionId: sessionId,
      fileId: item.id,
      fileToken: fileToken
    }), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      untrackXhr(xhr);
      if (state.canceled) { done(false, 0); return; }
      done(xhr.status === 200, xhr.status);
    };
    xhr.send('{}');
  }

  function cancelUpload() {
    if (!state.isBusy) return;
    state.canceled = true;
    var xhrs = state.activeXhrs.slice();
    state.activeXhrs = [];
    for (var i = 0; i < xhrs.length; i++) {
      try { xhrs[i].abort(); } catch (e) {}
    }
    for (var j = 0; j < state.files.length; j++) {
      if (state.files[j].status === 'sending') {
        state.files[j].status = 'failed';
      }
    }
    if (state.activeSessionId) {
      var xhr = new XMLHttpRequest();
      xhr.open('POST', buildUrl(BASE_API + '/cancel', { sessionId: state.activeSessionId }), true);
      xhr.send();
      state.activeSessionId = null;
    }
    setBusy(false);
    el.overallProgress.className = 'overall-progress';
    showBanner('warn', t('canceled', 'Upload canceled.'));
  }

  function sendMessage() {
    if (state.isBusy) return;
    var msg = el.messageInput.value;
    if (!msg || !msg.trim()) {
      showBanner('warn', t('emptyMessage', 'Please enter a message first.'));
      return;
    }

    setBusy(true);
    showBanner('warn', t('waitingConfirmation', 'Waiting for receiver confirmation...'));

    var pin = el.pinInput.value.trim();
    var xhr = new XMLHttpRequest();
    trackXhr(xhr);
    xhr.open('POST', buildUrl(BASE_API + '/prepare-upload', pin ? { pin: pin } : null), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      untrackXhr(xhr);
      setBusy(false);

      if (xhr.status === 200) {
        el.messageInput.value = '';
        showBanner('success', t('messageSuccess', 'Text message sent.'));
        fetchInfo(true, true);
        return;
      }
      handlePrepareFailure(xhr);
    };
    xhr.send(JSON.stringify({
      senderName: el.senderNameInput.value.trim(),
      message: msg
    }));
  }

  function extractClipboardFiles(clipboardData) {
    var result = [];
    if (!clipboardData) return result;
    if (clipboardData.files && clipboardData.files.length > 0) {
      for (var i = 0; i < clipboardData.files.length; i++) {
        result.push(clipboardData.files[i]);
      }
      return result;
    }
    if (clipboardData.items && clipboardData.items.length > 0) {
      for (var j = 0; j < clipboardData.items.length; j++) {
        var it = clipboardData.items[j];
        if (it.kind === 'file' && typeof it.getAsFile === 'function') {
          var f = it.getAsFile();
          if (f) result.push(f);
        }
      }
    }
    return result;
  }

  document.addEventListener('paste', function (e) {
    if (state.isBusy || !state.info) return;
    var active = document.activeElement;
    var isInput = active && (active.tagName === 'INPUT' || active.tagName === 'TEXTAREA');
    var pastedFiles = extractClipboardFiles(e.clipboardData);
    if (pastedFiles.length > 0) {
      e.preventDefault();
      addFiles(pastedFiles);
      return;
    }
    if (isInput) return;
  });

  // Event bindings
  el.selectFilesBtn.addEventListener('click', function (e) {
    e.stopPropagation();
    if (!state.isBusy) el.fileInput.click();
  });

  el.dropzone.addEventListener('click', function () {
    if (!state.isBusy) el.fileInput.click();
  });

  el.dropzone.addEventListener('keydown', function (e) {
    if ((e.key === 'Enter' || e.key === ' ') && !state.isBusy) {
      e.preventDefault();
      el.fileInput.click();
    }
  });

  el.fileInput.addEventListener('change', function () {
    if (el.fileInput.files && el.fileInput.files.length > 0) {
      addFiles(el.fileInput.files);
      el.fileInput.value = '';
    }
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
      addFiles(e.dataTransfer.files);
    }
  });

  el.clearFilesBtn.addEventListener('click', function () {
    if (state.isBusy) return;
    state.files = [];
    renderFileList();
  });

  el.sendFilesBtn.addEventListener('click', function () {
    sendFiles(false);
  });
  if (el.retryFailedBtn) {
    el.retryFailedBtn.addEventListener('click', function () {
      sendFiles(true);
    });
  }
  el.cancelUploadBtn.addEventListener('click', cancelUpload);
  el.sendMessageBtn.addEventListener('click', sendMessage);

  initTheme();
  if (!token) {
    lockInterface('Missing access token.');
  } else {
    fetchInfo(false);
  }
})();
