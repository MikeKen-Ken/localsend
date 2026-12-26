(function () {
  var BASE_API = '/api/localsend/v2/web-receive';
  var CHUNK_SIZE = 8 * 1024 * 1024;
  var token = getQueryParam('token');

  var state = {
    info: null,
    i18n: {},
    files: [], // { id, file, status, loaded, error }
    isBusy: false,
    canceled: false,
    activeSessionId: null,
    activeXhr: null,
    expiresAtMs: null,
    clockOffsetMs: 0,
    countdownTimer: null
  };

  var el = {
    pageTitle: document.getElementById('page-title'),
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
    el.mainPanels.style.display = 'none';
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
      img.onerror = function () {
        renderAvatarPlaceholder(alias);
      };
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

        el.receiverCard.style.display = 'flex';
        el.mainPanels.style.display = 'flex';
        renderAvatar(info);
        applyI18n();

        if (info.requirePin) {
          el.pinField.style.display = 'block';
          el.metaGrid.className = 'field-grid two-cols';
        } else {
          el.pinField.style.display = 'none';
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
    if (state.isBusy || !fileList) return;
    for (var i = 0; i < fileList.length; i++) {
      var f = fileList[i];
      var id = 'f_' + Date.now() + '_' + Math.random().toString(36).slice(2, 8) + '_' + i;
      state.files.push({
        id: id,
        file: f,
        status: 'queue',
        loaded: 0,
        error: null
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

  function renderFileList() {
    el.fileList.innerHTML = '';
    if (state.files.length === 0) {
      el.selectedSection.style.display = 'none';
      el.totalSummary.textContent = '';
      el.sendFilesBtn.disabled = true;
      return;
    }

    el.selectedSection.style.display = 'block';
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
      if (item.status === 'sending') {
        var pct = item.file.size > 0 ? Math.round((item.loaded / item.file.size) * 100) : 100;
        statusSpan.textContent = t('sending', 'Sending') + ' ' + pct + '%';
      } else if (item.status === 'finished') {
        statusSpan.textContent = t('finished', 'Finished');
      } else if (item.status === 'failed') {
        statusSpan.textContent = t('failed', 'Failed');
      } else {
        statusSpan.textContent = t('queue', 'Queued');
      }
      meta.appendChild(statusSpan);

      if (!state.isBusy) {
        var removeBtn = document.createElement('button');
        removeBtn.type = 'button';
        removeBtn.className = 'btn btn-outline btn-sm';
        removeBtn.textContent = '×';
        (function (fileId) {
          removeBtn.onclick = function () {
            removeFile(fileId);
          };
        })(item.id);
        meta.appendChild(removeBtn);
      }

      top.appendChild(nameSpan);
      top.appendChild(meta);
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

      el.fileList.appendChild(row);
    }

    el.totalSummary.textContent = state.files.length + ' · ' + formatBytes(totalBytes);
    el.sendFilesBtn.disabled = state.isBusy || state.files.length === 0;
  }

  function setBusy(busy) {
    state.isBusy = busy;
    el.dropzone.className = busy ? 'dropzone disabled' : 'dropzone';
    el.clearFilesBtn.disabled = busy;
    el.sendFilesBtn.disabled = busy || state.files.length === 0;
    el.sendMessageBtn.disabled = busy;
    el.cancelUploadBtn.style.display = busy ? 'inline-flex' : 'none';
    renderFileList();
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

  function sendFiles() {
    if (state.isBusy) return;
    if (state.files.length === 0) {
      showBanner('warn', t('noFilesSelected', 'Please select at least one file.'));
      return;
    }

    state.canceled = false;
    state.activeSessionId = null;
    for (var i = 0; i < state.files.length; i++) {
      state.files[i].status = 'queue';
      state.files[i].loaded = 0;
      state.files[i].error = null;
    }

    setBusy(true);
    showBanner('warn', t('waitingConfirmation', 'Waiting for receiver confirmation...'));

    var payload = {
      senderName: el.senderNameInput.value.trim(),
      files: state.files.map(function (item) {
        return {
          id: item.id,
          fileName: item.file.name,
          size: item.file.size
        };
      })
    };

    var pin = el.pinInput.value.trim();
    var xhr = new XMLHttpRequest();
    state.activeXhr = xhr;
    xhr.open('POST', buildUrl(BASE_API + '/prepare-upload', pin ? { pin: pin } : null), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      state.activeXhr = null;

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
      uploadNextFile(0, data.sessionId, data.files, Date.now(), 0);
    };
    xhr.send(JSON.stringify(payload));
  }

  function uploadNextFile(index, sessionId, fileTokens, startTimeMs, completedBytes) {
    if (state.canceled) {
      setBusy(false);
      el.overallProgress.className = 'overall-progress';
      showBanner('warn', t('canceled', 'Upload canceled.'));
      return;
    }

    if (index >= state.files.length) {
      setBusy(false);
      el.overallProgress.className = 'overall-progress';
      showBanner('success', t('uploadSuccess', 'All files sent successfully.'));
      state.files = [];
      state.activeSessionId = null;
      renderFileList();
      fetchInfo(true, true);
      return;
    }

    var item = state.files[index];
    var fileToken = fileTokens[item.id];
    item.status = 'sending';
    item.loaded = 0;
    el.overallProgress.className = 'overall-progress show';
    showBanner('warn', t('uploading', 'Uploading files...'));
    renderFileList();

    var totalBytes = 0;
    for (var i = 0; i < state.files.length; i++) {
      totalBytes += state.files[i].file.size;
    }

    function updateProgress(fileLoaded) {
      item.loaded = fileLoaded;
      var overallLoaded = completedBytes + fileLoaded;
      var pct = totalBytes > 0 ? Math.min(100, Math.round((overallLoaded / totalBytes) * 100)) : 100;
      var elapsedSec = Math.max(0.1, (Date.now() - startTimeMs) / 1000);
      var speed = overallLoaded / elapsedSec;
      el.overallLabel.textContent = pct + '% (' + formatBytes(overallLoaded) + ' / ' + formatBytes(totalBytes) + ')';
      el.overallSpeed.textContent = formatBytes(speed) + '/s';
      el.overallFill.style.width = pct + '%';
      renderFileList();
    }

    function uploadChunk(offset, retries) {
      if (state.canceled) {
        item.status = 'failed';
        setBusy(false);
        el.overallProgress.className = 'overall-progress';
        showBanner('warn', t('canceled', 'Upload canceled.'));
        return;
      }

      if (offset >= item.file.size) {
        finalizeFile();
        return;
      }

      var end = Math.min(offset + CHUNK_SIZE, item.file.size);
      var slice = item.file.slice(offset, end);

      var xhr = new XMLHttpRequest();
      state.activeXhr = xhr;
      xhr.open('POST', buildUrl(BASE_API + '/upload-chunk', {
        sessionId: sessionId,
        fileId: item.id,
        fileToken: fileToken,
        offset: offset
      }), true);
      xhr.setRequestHeader('Content-Type', 'application/octet-stream');

      xhr.upload.onprogress = function (evt) {
        if (!evt.lengthComputable) return;
        updateProgress(offset + evt.loaded);
      };

      xhr.onreadystatechange = function () {
        if (xhr.readyState !== 4) return;
        state.activeXhr = null;

        if (state.canceled) {
          item.status = 'failed';
          setBusy(false);
          el.overallProgress.className = 'overall-progress';
          showBanner('warn', t('canceled', 'Upload canceled.'));
          return;
        }

        if (xhr.status === 200) {
          var res = safeJsonParse(xhr.responseText) || {};
          var nextOffset = typeof res.receivedBytes === 'number' ? res.receivedBytes : end;
          updateProgress(nextOffset);
          uploadChunk(nextOffset, 0);
          return;
        }

        if (xhr.status === 409 && retries < 3) {
          var conflict = safeJsonParse(xhr.responseText);
          if (conflict && typeof conflict.receivedBytes === 'number') {
            uploadChunk(conflict.receivedBytes, retries + 1);
            return;
          }
        }

        if (retries < 3) {
          setTimeout(function () {
            if (state.canceled) return;
            var sxhr = new XMLHttpRequest();
            sxhr.open('GET', buildUrl(BASE_API + '/upload-status', {
              sessionId: sessionId,
              fileId: item.id,
              fileToken: fileToken
            }), true);
            sxhr.onreadystatechange = function () {
              if (sxhr.readyState !== 4) return;
              if (sxhr.status === 200) {
                var st = safeJsonParse(sxhr.responseText) || {};
                uploadChunk(st.receivedBytes || 0, retries + 1);
              } else {
                item.status = 'failed';
                setBusy(false);
                el.overallProgress.className = 'overall-progress';
                showBanner('error', t('uploadFailed', 'Upload failed') + ' (' + sxhr.status + ')');
                renderFileList();
              }
            };
            sxhr.send();
          }, 600);
          return;
        }

        item.status = 'failed';
        setBusy(false);
        el.overallProgress.className = 'overall-progress';
        showBanner('error', t('uploadFailed', 'Upload failed') + ' (' + xhr.status + ')');
        renderFileList();
      };

      xhr.send(slice);
    }

    function finalizeFile() {
      var xhr = new XMLHttpRequest();
      state.activeXhr = xhr;
      xhr.open('POST', buildUrl(BASE_API + '/upload-finish', {
        sessionId: sessionId,
        fileId: item.id,
        fileToken: fileToken
      }), true);
      xhr.setRequestHeader('Content-Type', 'application/json');
      xhr.onreadystatechange = function () {
        if (xhr.readyState !== 4) return;
        state.activeXhr = null;
        if (state.canceled) {
          item.status = 'failed';
          setBusy(false);
          el.overallProgress.className = 'overall-progress';
          showBanner('warn', t('canceled', 'Upload canceled.'));
          return;
        }
        if (xhr.status === 200) {
          item.status = 'finished';
          item.loaded = item.file.size;
          uploadNextFile(index + 1, sessionId, fileTokens, startTimeMs, completedBytes + item.file.size);
          return;
        }
        item.status = 'failed';
        setBusy(false);
        el.overallProgress.className = 'overall-progress';
        showBanner('error', t('uploadFailed', 'Upload failed') + ' (' + xhr.status + ')');
        renderFileList();
      };
      xhr.send('{}');
    }

    uploadChunk(0, 0);
  }

  function cancelUpload() {
    if (!state.isBusy) return;
    state.canceled = true;
    if (state.activeXhr) {
      state.activeXhr.abort();
      state.activeXhr = null;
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
    state.activeXhr = xhr;
    xhr.open('POST', buildUrl(BASE_API + '/prepare-upload', pin ? { pin: pin } : null), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      state.activeXhr = null;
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

  el.sendFilesBtn.addEventListener('click', sendFiles);
  el.cancelUploadBtn.addEventListener('click', cancelUpload);
  el.sendMessageBtn.addEventListener('click', sendMessage);

  if (!token) {
    lockInterface('Missing access token.');
  } else {
    fetchInfo(false);
  }
})();
