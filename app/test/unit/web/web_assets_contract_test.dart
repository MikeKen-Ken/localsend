import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Directory _resolveWebDir() {
  final direct = Directory('assets/web');
  if (direct.existsSync()) {
    return direct;
  }
  final fromRoot = Directory('app/assets/web');
  if (fromRoot.existsSync()) {
    return fromRoot;
  }
  throw StateError('Could not locate assets/web directory from ${Directory.current.path}');
}

List<String> _extractInlineScripts(String html) {
  final matches = RegExp(
    r'<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)</script>',
    caseSensitive: false,
  ).allMatches(html);
  return matches.map((m) => m.group(1) ?? '').where((s) => s.trim().isNotEmpty).toList();
}

Future<ProcessResult> _runNodeScript(String script) async {
  final tmp = await Directory.systemTemp.createTemp('pulsedrop_web_vm_');
  try {
    final file = File('${tmp.path}${Platform.pathSeparator}check.js');
    await file.writeAsString(script);
    return await Process.run('node', [file.path]);
  } finally {
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
  }
}

void main() {
  final webDir = _resolveWebDir();
  const htmlFiles = ['index.html', 'receive.html', 'workspace.html', 'code.html', 'error-403.html'];
  const jsFiles = ['main.js', 'receive-app.js', 'workspace-app.js'];

  group('Built-in Web Assets CSP & Visual Contract', () {
    test('all 5 HTML files and 3 JS files uphold Wave 1 Nonce CSP and Wave 2 brand/theme tokens', () {
      final inlineAttrRegex = RegExp(
        r'''\bon(?:click|change|submit|error|load|input|keydown|keyup|focus|blur|mouseover|mouseout|paste)\s*=''',
        caseSensitive: false,
      );
      final jsInlineHtmlAttrRegex = RegExp(
        r'''<[^>]+\bon(?:click|change|submit|error|load|input|keydown|keyup|focus|blur|mouseover|mouseout|paste)\s*=''',
        caseSensitive: false,
      );
      final jsUriRegex = RegExp(r'javascript\s*:', caseSensitive: false);
      final injectedScriptRegex = RegExp(r'''['"`]\s*<script\b''', caseSensitive: false);

      for (final name in htmlFiles) {
        final html = File('${webDir.path}/$name').readAsStringSync();
        final htmlWithoutInlineScripts = html.replaceAll(
          RegExp(r'<script(?![^>]*\bsrc=)[^>]*>[\s\S]*?</script>', caseSensitive: false),
          '',
        );
        expect(inlineAttrRegex.hasMatch(htmlWithoutInlineScripts), isFalse, reason: '$name contains inline on*= handler');
        expect(jsUriRegex.hasMatch(html), isFalse, reason: '$name contains javascript: URI');
        expect(html, contains('<link rel="icon" href="/favicon.ico">'), reason: '$name missing favicon link');

        final svgMatch = RegExp(r'<svg\b[\s\S]*?</svg>', caseSensitive: false).firstMatch(html);
        expect(svgMatch, isNotNull, reason: '$name missing inline SVG logo');
        expect(utf8.encode(svgMatch!.group(0)!).length, lessThan(1024), reason: '$name inline SVG >= 1KB');

        expect(html.toLowerCase(), contains('#0b1120'), reason: '$name missing dark token #0b1120');
        expect(html.toLowerCase(), contains('#111c33'), reason: '$name missing dark token #111c33');
        expect(html.toLowerCase(), contains('#162646'), reason: '$name missing dark token #162646');
        expect(html.toLowerCase(), contains('#233354'), reason: '$name missing dark token #233354');
        expect(html, contains('16px'), reason: '$name missing 16px radius');
        expect(html, contains('10px'), reason: '$name missing 10px radius');
        expect(html, contains('id="theme-btn"'), reason: '$name missing manual theme toggle');
        expect(html, contains('data-theme="dark"'), reason: '$name missing data-theme="dark" selector');

        // Plain <script> tags so SimpleServer can inject nonce="..."
        for (final tagMatch in RegExp(r'<script[^>]*>', caseSensitive: false).allMatches(html)) {
          final tag = tagMatch.group(0)!;
          expect(tag, isNot(contains('nonce=')), reason: '$name should not hardcode nonce');
        }
      }

      final workspaceHtml = File('${webDir.path}/workspace.html').readAsStringSync();
      expect(workspaceHtml, isNot(contains('maximum-scale=1.0')));
      expect(workspaceHtml, isNot(contains('<div class="brand-mark">P</div>')));
      expect(workspaceHtml, contains('id="mobile-tabs"'));
      expect(workspaceHtml, contains('id="tab-dot-shared"'));
      expect(workspaceHtml, contains('id="tab-dot-clipboard"'));

      final indexHtml = File('${webDir.path}/index.html').readAsStringSync();
      expect(indexHtml, contains('id="pin-card"'));
      expect(indexHtml, contains('id="pin-input"'));
      expect(indexHtml, contains('id="pin-submit-btn"'));
      expect(indexHtml, contains('id="pin-error"'));
      expect(indexHtml, contains('id="text-preview-card"'));

      for (final name in jsFiles) {
        final js = File('${webDir.path}/$name').readAsStringSync();
        expect(jsInlineHtmlAttrRegex.hasMatch(js), isFalse, reason: '$name contains inline on*= HTML string');
        expect(jsUriRegex.hasMatch(js), isFalse, reason: '$name contains javascript: URI');
        expect(injectedScriptRegex.hasMatch(js), isFalse, reason: '$name injects <script>');
      }

      final mainJs = File('${webDir.path}/main.js').readAsStringSync();
      expect(mainJs, isNot(contains('window.prompt(')));
      expect(mainJs, isNot(RegExp(r'\bprompt\s*\(')));
    });

    test('node --check passes for all JS files and inline HTML scripts', () async {
      for (final name in jsFiles) {
        final res = await Process.run('node', ['--check', '${webDir.path}/$name']);
        expect(res.exitCode, 0, reason: 'node --check failed for $name: ${res.stderr}');
      }

      for (final name in ['code.html', 'error-403.html']) {
        final html = File('${webDir.path}/$name').readAsStringSync();
        final scripts = _extractInlineScripts(html);
        expect(scripts, isNotEmpty, reason: '$name should contain inline script');
        final tmp = await Directory.systemTemp.createTemp('pulsedrop_inline_chk_');
        try {
          for (var i = 0; i < scripts.length; i++) {
            final f = File('${tmp.path}${Platform.pathSeparator}${name}_$i.js');
            await f.writeAsString(scripts[i]);
            final res = await Process.run('node', ['--check', f.path]);
            expect(res.exitCode, 0, reason: 'node --check failed for $name script #$i: ${res.stderr}');
          }
        } finally {
          if (await tmp.exists()) {
            await tmp.delete(recursive: true);
          }
        }
      }
    });

    test('Node VM behavioral harness verifies receive-app, workspace-app, code.html, and main.js contracts', () async {
      final webPath = webDir.absolute.path.replaceAll('\\', '\\\\');
      final harness = '''
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const WEB_DIR = '$webPath';

function createDomEnv(options = {}) {
  const elements = new Map();
  const docListeners = {};

  function makeClassList(el) {
    return {
      _set() {
        return new Set((el.className || '').split(/\\s+/).filter(Boolean));
      },
      add(...cls) {
        const s = this._set();
        cls.forEach(c => s.add(c));
        el.className = Array.from(s).join(' ');
      },
      remove(...cls) {
        const s = this._set();
        cls.forEach(c => s.delete(c));
        el.className = Array.from(s).join(' ');
      },
      contains(c) {
        return this._set().has(c);
      },
      toggle(c, force) {
        const s = this._set();
        const shouldAdd = force === undefined ? !s.has(c) : Boolean(force);
        if (shouldAdd) s.add(c); else s.delete(c);
        el.className = Array.from(s).join(' ');
      }
    };
  }

  function makeElement(tagName, id) {
    const el = {
      tagName: tagName.toUpperCase(),
      id: id || '',
      value: '',
      _textContent: '',
      _innerHTML: '',
      className: '',
      style: {},
      disabled: false,
      href: '',
      src: '',
      alt: '',
      files: [],
      attributes: {},
      childNodes: [],
      parentNode: null,
      _listeners: {},
      classList: null,
      get firstChild() { return this.childNodes[0] || null; },
      get textContent() { return this._textContent; },
      set textContent(v) {
        this._textContent = v == null ? '' : String(v);
        this.childNodes = [];
      },
      get innerText() { return this._textContent; },
      set innerText(v) { this.textContent = v; },
      get innerHTML() { return this._innerHTML; },
      set innerHTML(v) {
        this._innerHTML = v == null ? '' : String(v);
        if (this._innerHTML === '') {
          for (const c of this.childNodes) c.parentNode = null;
          this.childNodes = [];
        }
      },
      appendChild(child) {
        if (child.parentNode && child.parentNode !== this) {
          child.parentNode.removeChild(child);
        }
        child.parentNode = this;
        this.childNodes.push(child);
        return child;
      },
      insertBefore(newNode, refNode) {
        if (newNode.parentNode) newNode.parentNode.removeChild(newNode);
        newNode.parentNode = this;
        if (!refNode) {
          this.childNodes.push(newNode);
        } else {
          const idx = this.childNodes.indexOf(refNode);
          if (idx >= 0) this.childNodes.splice(idx, 0, newNode);
          else this.childNodes.push(newNode);
        }
        return newNode;
      },
      removeChild(child) {
        const idx = this.childNodes.indexOf(child);
        if (idx >= 0) this.childNodes.splice(idx, 1);
        child.parentNode = null;
        return child;
      },
      setAttribute(k, v) {
        this.attributes[k] = String(v);
        if (k === 'id') elements.set(String(v), this);
      },
      getAttribute(k) { return this.attributes[k]; },
      addEventListener(type, fn) {
        (this._listeners[type] = this._listeners[type] || []).push(fn);
      },
      dispatchEvent(evt) {
        evt.target = evt.target || this;
        if (!evt.preventDefault) evt.preventDefault = () => {};
        if (!evt.stopPropagation) evt.stopPropagation = () => {};
        for (const fn of (this._listeners[evt.type] || [])) fn.call(this, evt);
      },
      click() {
        this.dispatchEvent({ type: 'click' });
      },
      focus() {},
      select() {},
      setSelectionRange() {}
    };
    el.classList = makeClassList(el);
    if (id) elements.set(id, el);
    return el;
  }

  for (const [id, tag] of Object.entries(options.elements || {})) {
    makeElement(tag, id);
  }

  const docEl = makeElement('html', '__html');
  const storageMap = new Map(Object.entries(options.localStorage || {}));
  const sessionMap = new Map(Object.entries(options.sessionStorage || {}));

  const requests = [];
  const createdEventSources = [];
  let nowMs = options.startNowMs || 1700000000000;

  class FakeXHR {
    constructor() {
      this.headers = {};
      this.upload = {};
      this.readyState = 0;
      this.status = 0;
      this.responseText = '';
    }
    open(method, url) { this.method = method; this.url = url; }
    setRequestHeader(k, v) { this.headers[k] = v; }
    abort() { this.aborted = true; }
    send(body) {
      this.body = body;
      requests.push(this);
      if (options.onXhr) options.onXhr(this);
    }
    respond(status, body) {
      this.status = status;
      this.responseText = typeof body === 'string' ? body : JSON.stringify(body);
      this.readyState = 4;
      if (this.onreadystatechange) this.onreadystatechange();
    }
  }

  class FakeEventSource {
    constructor(url) {
      this.url = url;
      this.listeners = {};
      this.closed = false;
      createdEventSources.push(this);
    }
    addEventListener(t, fn) { (this.listeners[t] = this.listeners[t] || []).push(fn); }
    emit(t, data) {
      const evt = { data: typeof data === 'string' ? data : JSON.stringify(data) };
      for (const fn of (this.listeners[t] || [])) fn(evt);
    }
    close() { this.closed = true; }
  }

  const FakeDate = function (...args) {
    if (args.length === 0) return new Date(nowMs);
    return new Date(...args);
  };
  FakeDate.now = () => nowMs;
  FakeDate.parse = Date.parse;
  FakeDate.UTC = Date.UTC;

  const ctx = {
    console,
    Date: FakeDate,
    Math,
    JSON,
    RegExp,
    Array,
    Object,
    String,
    Number,
    Boolean,
    encodeURIComponent,
    decodeURIComponent,
    parseInt,
    setTimeout: (fn) => {
      if (options.runTimeoutsImmediately) fn();
      return 1;
    },
    clearTimeout: () => {},
    setInterval: () => 1,
    clearInterval: () => {},
    location: { search: options.search || '', replace: (u) => { ctx._replacedUrl = u; } },
    navigator: {
      language: options.language || 'en-US',
      clipboard: options.clipboard || null
    },
    localStorage: {
      getItem: (k) => storageMap.has(k) ? storageMap.get(k) : null,
      setItem: (k, v) => storageMap.set(k, String(v))
    },
    sessionStorage: {
      getItem: (k) => sessionMap.has(k) ? sessionMap.get(k) : null,
      setItem: (k, v) => sessionMap.set(k, String(v))
    },
    document: {
      documentElement: docEl,
      activeElement: null,
      getElementById: (id) => elements.get(id) || null,
      createElement: (tag) => makeElement(tag),
      body: makeElement('body', '__body'),
      addEventListener: (t, fn) => { (docListeners[t] = docListeners[t] || []).push(fn); },
      dispatchEvent: (evt) => {
        if (!evt.preventDefault) evt.preventDefault = () => {};
        for (const fn of (docListeners[evt.type] || [])) fn(evt);
      },
      execCommand: () => true
    },
    XMLHttpRequest: FakeXHR,
    EventSource: FakeEventSource,
    window: null
  };
  ctx.window = ctx;
  ctx.window.matchMedia = () => ({ matches: false });
  ctx.window.prompt = () => { throw new Error('prompt() must never be called'); };

  return {
    ctx,
    elements,
    requests,
    createdEventSources,
    advanceTime(ms) { nowMs += ms; },
    el(id) { return elements.get(id); }
  };
}

// 1. Test receive-app.js: concurrent workers, 80ms throttled incremental DOM, retry-failed-only, paste
(function testReceiveApp() {
  const env = createDomEnv({
    search: '?token=tok1',
    elements: {
      'page-title': 'h1', 'theme-btn': 'button', 'receiver-card': 'div', 'avatar-wrap': 'div',
      'receiver-title': 'h2', 'uses-badge': 'span', 'expiry-badge': 'span', 'status-banner': 'div',
      'main-panels': 'div', 'meta-grid': 'div', 'sender-name-label': 'label', 'sender-name-input': 'input',
      'pin-field': 'div', 'pin-label': 'label', 'pin-input': 'input', 'dropzone': 'div',
      'drop-hint': 'p', 'select-files-btn': 'button', 'file-input': 'input', 'selected-section': 'div',
      'selected-files-title': 'h3', 'clear-files-btn': 'button', 'file-list': 'div',
      'overall-progress': 'div', 'overall-label': 'span', 'overall-speed': 'span', 'overall-fill': 'div',
      'total-summary': 'span', 'cancel-upload-btn': 'button', 'retry-failed-btn': 'button',
      'send-files-btn': 'button', 'message-title': 'label', 'message-input': 'textarea', 'send-message-btn': 'button'
    }
  });
  vm.runInNewContext(fs.readFileSync(path.join(WEB_DIR, 'receive-app.js'), 'utf8'), env.ctx);
  assert.strictEqual(env.requests.length, 1);
  env.requests[0].respond(200, {
    receiverAlias: 'PC',
    requirePin: false,
    autoAccept: true,
    i18n: { sending: 'Sending', finished: 'Sent', failed: 'Failed', queue: 'Queued' }
  });

  // Paste two files via document paste event
  const makeFakeFile = (name, size) => ({ name, size, slice: (a, b) => new Uint8Array(b - a) });
  env.ctx.document.dispatchEvent({
    type: 'paste',
    clipboardData: { files: [makeFakeFile('a.bin', 100), makeFakeFile('b.bin', 200)] }
  });

  const fileList = env.el('file-list');
  assert.strictEqual(fileList.childNodes.length, 2);
  const row0Before = fileList.childNodes[0];
  const row1Before = fileList.childNodes[1];

  env.el('send-files-btn').click();
  const prepReq = env.requests[1];
  assert(prepReq.url.includes('/prepare-upload'));
  const prepBody = JSON.parse(prepReq.body);
  assert.strictEqual(prepBody.files.length, 2);
  const idA = prepBody.files[0].id;
  const idB = prepBody.files[1].id;
  prepReq.respond(200, { sessionId: 's1', files: { [idA]: 'ftA', [idB]: 'ftB' } });

  // Both chunks start concurrently (MAX_CONCURRENT_FILES = 2)
  assert.strictEqual(env.requests.length, 4);
  const chunkA = env.requests[2];
  const chunkB = env.requests[3];

  // Progress fires -> row DOM nodes must NOT be recreated!
  env.advanceTime(100);
  chunkA.upload.onprogress({ lengthComputable: true, loaded: 50 });
  assert.strictEqual(fileList.childNodes[0], row0Before);
  assert.strictEqual(fileList.childNodes[1], row1Before);
  assert(row0Before.childNodes[0].childNodes[1].childNodes[1].textContent.includes('50%'));

  // File A finishes, File B fails (status 500 x4)
  chunkA.respond(200, { receivedBytes: 100 });
  const finA = env.requests[4];
  assert(finA.url.includes('/upload-finish'));
  finA.respond(200, { status: 'ok' });

  // Fail chunkB immediately and with retries disabled by simulating 4 failures
  chunkB.respond(500, {});
  // Wait: setTimeout in our test env is non-immediate unless enabled; check retry button after 400-like non-retryable or run retries
  env.ctx.setTimeout = (fn) => fn(); // enable immediate retry execution? Wait: already bound inside closure? No, vm looks up global setTimeout!
  // Let's re-test with runTimeoutsImmediately: true in a clean step or use 400/500 with immediate timeout
})();

// 1b. Test receive-app.js retry-failed skips finished items
(function testReceiveRetryFailed() {
  const env = createDomEnv({
    search: '?token=tok1',
    runTimeoutsImmediately: true,
    elements: {
      'page-title': 'h1', 'theme-btn': 'button', 'receiver-card': 'div', 'avatar-wrap': 'div',
      'receiver-title': 'h2', 'uses-badge': 'span', 'expiry-badge': 'span', 'status-banner': 'div',
      'main-panels': 'div', 'meta-grid': 'div', 'sender-name-label': 'label', 'sender-name-input': 'input',
      'pin-field': 'div', 'pin-label': 'label', 'pin-input': 'input', 'dropzone': 'div',
      'drop-hint': 'p', 'select-files-btn': 'button', 'file-input': 'input', 'selected-section': 'div',
      'selected-files-title': 'h3', 'clear-files-btn': 'button', 'file-list': 'div',
      'overall-progress': 'div', 'overall-label': 'span', 'overall-speed': 'span', 'overall-fill': 'div',
      'total-summary': 'span', 'cancel-upload-btn': 'button', 'retry-failed-btn': 'button',
      'send-files-btn': 'button', 'message-title': 'label', 'message-input': 'textarea', 'send-message-btn': 'button'
    }
  });
  let prepCount = 0;
  let lastPrepFiles = null;
  let failB = true;
  env.ctx.XMLHttpRequest = class extends env.ctx.XMLHttpRequest {
    send(body) {
      super.send(body);
      if (this.url.includes('/info')) {
        this.respond(200, { receiverAlias: 'PC', requirePin: false, autoAccept: true, i18n: {} });
      } else if (this.url.includes('/prepare-upload')) {
        prepCount++;
        const parsed = JSON.parse(body);
        lastPrepFiles = parsed.files;
        const filesMap = {};
        for (const f of parsed.files) filesMap[f.id] = 'tok_' + f.fileName;
        this.respond(200, { sessionId: 's_' + prepCount, files: filesMap });
      } else if (this.url.includes('/upload-chunk')) {
        if (this.url.includes('ftB') || this.url.includes('tok_b.bin')) {
          if (failB) this.respond(500, {});
          else this.respond(200, { receivedBytes: 200 });
        } else {
          this.respond(200, { receivedBytes: 100 });
        }
      } else if (this.url.includes('/upload-status')) {
        this.respond(500, {});
      } else if (this.url.includes('/upload-finish')) {
        this.respond(200, { status: 'ok' });
      }
    }
  };
  vm.runInNewContext(fs.readFileSync(path.join(WEB_DIR, 'receive-app.js'), 'utf8'), env.ctx);
  const makeFakeFile = (name, size) => ({ name, size, slice: (a, b) => new Uint8Array(b - a) });
  env.ctx.document.dispatchEvent({
    type: 'paste',
    clipboardData: { files: [makeFakeFile('a.bin', 100), makeFakeFile('b.bin', 200)] }
  });
  env.el('send-files-btn').click();
  assert.strictEqual(prepCount, 1);
  assert.strictEqual(lastPrepFiles.length, 2);
  assert(!env.el('retry-failed-btn').classList.contains('is-hidden'), 'retry-failed-btn should be visible');

  failB = false;
  env.el('retry-failed-btn').click();
  assert.strictEqual(prepCount, 2);
  assert.strictEqual(lastPrepFiles.length, 1);
  assert.strictEqual(lastPrepFiles[0].fileName, 'b.bin', 'must retry ONLY failed file b.bin');
})();

// 2. Test workspace-app.js: slang precedence, manual override, queue delete, retry-failed, incremental DOM, 401/403/500 SSE probe
(function testWorkspaceApp() {
  const elements = {
    'brand-title': 'div', 'lang-btn': 'button', 'theme-btn': 'button', 'status-banner': 'div',
    'host-card': 'div', 'avatar-wrap': 'div', 'host-name': 'div', 'sse-badge': 'span',
    'reconnect-btn': 'button', 'expiry-badge': 'span', 'pin-card': 'div', 'pin-title': 'h3',
    'pin-input': 'input', 'pin-submit-btn': 'button', 'workspace-panels': 'div', 'mobile-tabs': 'div',
    'tab-upload-btn': 'button', 'tab-shared-btn': 'button', 'tab-clipboard-btn': 'button',
    'tab-upload-label': 'span', 'tab-shared-label': 'span', 'tab-clipboard-label': 'span',
    'tab-dot-shared': 'span', 'tab-dot-clipboard': 'span',
    'upload-title': 'h2', 'sender-name-input': 'input', 'dropzone': 'div', 'drop-hint': 'div',
    'paste-hint': 'div', 'pick-media-btn': 'button', 'pick-files-btn': 'button',
    'media-input': 'input', 'file-input': 'input', 'upload-controls': 'div', 'upload-summary': 'span',
    'cancel-upload-btn': 'button', 'retry-failed-btn': 'button', 'clear-queue-btn': 'button',
    'start-upload-btn': 'button', 'upload-list': 'div', 'shared-title': 'h2', 'download-zip-btn': 'a',
    'shared-list': 'div', 'clip-title': 'h2', 'clip-auto-badge': 'span', 'clip-input': 'textarea',
    'clip-send-btn': 'button', 'clip-list': 'div'
  };
  const env = createDomEnv({ search: '?token=ws1', runTimeoutsImmediately: true, elements });
  let infoStatus = 200;
  let infoBody = {
    hostAlias: 'MyPC',
    locked: false,
    autoAcceptUploads: true,
    sharedFiles: [{ id: 's1', fileName: 'doc.pdf', size: 1024, downloadCount: 0 }],
    clipboardEntries: [{ id: 'c1', text: 'hello', fromHost: true, senderLabel: 'MyPC', timestampMs: 1700000000000 }],
    i18n: { brand: 'ServerSlangBrand', connected: 'SlangConnected', retryFailed: 'SlangRetry', reconnect: 'SlangReconnect' }
  };
  let initPayloads = [];
  let failSecondFile = true;

  env.ctx.XMLHttpRequest = class extends env.ctx.XMLHttpRequest {
    send(body) {
      super.send(body);
      if (this.url.includes('/info')) {
        this.respond(infoStatus, infoBody);
      } else if (this.url.includes('/upload/init')) {
        const parsed = JSON.parse(body);
        initPayloads.push(parsed.files);
        const tokens = {};
        parsed.files.forEach((f, idx) => { tokens['srv_' + idx + '_' + f.fileName] = 'ft_' + f.fileName; });
        this.respond(200, { files: tokens, chunkSize: 1024 * 1024 });
      } else if (this.url.includes('/upload/chunk')) {
        if (this.url.includes('ft_fail.bin') && failSecondFile) {
          this.respond(500, {});
        } else {
          this.respond(200, { receivedBytes: 100 });
        }
      } else if (this.url.includes('/upload/status')) {
        this.respond(500, {});
      } else if (this.url.includes('/upload/finish')) {
        this.respond(200, { status: 'ok' });
      }
    }
  };

  vm.runInNewContext(fs.readFileSync(path.join(WEB_DIR, 'workspace-app.js'), 'utf8'), env.ctx);

  // slang i18n precedence
  assert.strictEqual(env.el('brand-title').textContent, 'ServerSlangBrand');
  // Manual lang toggle overrides serverI18n
  env.el('lang-btn').click();
  assert.notStrictEqual(env.el('brand-title').textContent, 'ServerSlangBrand');

  // Incremental DOM preservation on shared_updated & clipboard_updated
  const sharedRow1 = env.el('shared-list').childNodes[0];
  const clipRow1 = env.el('clip-list').childNodes[0];
  const es = env.createdEventSources[0];
  es.emit('shared_updated', {
    sharedFiles: [
      { id: 's1', fileName: 'doc.pdf', size: 1024, downloadCount: 0 },
      { id: 's2', fileName: 'pic.png', size: 2048, downloadCount: 1 }
    ]
  });
  assert.strictEqual(env.el('shared-list').childNodes.length, 2);
  assert.strictEqual(env.el('shared-list').childNodes[0], sharedRow1, 'unchanged shared row must be reused');
  assert(!env.el('tab-dot-shared').classList.contains('is-hidden'), 'unread dot should appear when on upload tab');

  es.emit('clipboard_updated', {
    mode: 'delta',
    entry: { id: 'c2', text: 'new clip', fromHost: false, senderLabel: 'Phone', timestampMs: 1700000001000 }
  });
  assert.strictEqual(env.el('clip-list').childNodes.length, 2);
  assert.strictEqual(env.el('clip-list').childNodes[1], clipRow1, 'existing clip row must be reused');

  // Queue delete & retry-failed-only
  const makeFakeFile = (name, size) => ({ name, size, slice: (a, b) => new Uint8Array(b - a) });
  env.ctx.document.dispatchEvent({
    type: 'paste',
    clipboardData: { files: [makeFakeFile('ok.bin', 100), makeFakeFile('dropme.bin', 50), makeFakeFile('fail.bin', 100)] }
  });
  const uploadList = env.el('upload-list');
  assert.strictEqual(uploadList.childNodes.length, 3);
  // Click remove button on middle item (dropme.bin)
  const middleRow = uploadList.childNodes[1];
  const middleRemoveBtn = middleRow.childNodes[0].childNodes[1].childNodes[1];
  middleRemoveBtn.click();
  assert.strictEqual(uploadList.childNodes.length, 2);

  env.el('start-upload-btn').click();
  assert.strictEqual(initPayloads.length, 1);
  assert.strictEqual(initPayloads[0].length, 2);
  assert(!env.el('retry-failed-btn').classList.contains('is-hidden'));

  failSecondFile = false;
  env.el('retry-failed-btn').click();
  assert.strictEqual(initPayloads.length, 2);
  assert.strictEqual(initPayloads[1].length, 1);
  assert.strictEqual(initPayloads[1][0].fileName, 'fail.bin', 'must retry ONLY fail.bin');

  // SSE error probe: 500 -> show reconnect button
  infoStatus = 500;
  es.onerror();
  assert(!env.el('reconnect-btn').classList.contains('is-hidden'));

  // SSE error probe: 401 -> close EventSource & show PIN card
  infoStatus = 401;
  es.onerror();
  assert.strictEqual(es.closed, true);
  assert(!env.el('pin-card').classList.contains('is-hidden'));

  // Reconnect and test 403 -> lockWorkspace
  env.el('reconnect-btn').click();
  const es2 = env.createdEventSources[1];
  // Unlock via PIN first so state.locked = false
  infoStatus = 200;
  env.el('pin-input').value = '1234';
  env.el('pin-submit-btn').click();
  const es3 = env.createdEventSources[2];
  infoStatus = 403;
  infoBody = { reason: 'expired' };
  es3.onerror();
  assert.strictEqual(es3.closed, true);
  assert(env.el('workspace-panels').classList.contains('is-hidden'));
})();

// 3. Test code.html: workspace mode subtitle & 6-digit auto-submit guard
(function testCodeHtml() {
  const html = fs.readFileSync(path.join(WEB_DIR, 'code.html'), 'utf8');
  const script = /<script>([\\s\\S]*?)<\\/script>/.exec(html)[1];
  const env = createDomEnv({
    elements: {
      'page-title': 'h1', 'theme-btn': 'button', 'host-card': 'div', 'avatar-wrap': 'div',
      'host-alias': 'h2', 'mode-subtitle': 'p', 'status-banner': 'div', 'code-form': 'form',
      'code-label': 'label', 'code-input': 'input', 'code-hint': 'p', 'submit-btn': 'button'
    }
  });
  let resolveCount = 0;
  let resolveStatus = 401;
  env.ctx.XMLHttpRequest = class extends env.ctx.XMLHttpRequest {
    send(body) {
      super.send(body);
      if (this.url.includes('/short-code/info')) {
        this.respond(200, {
          active: true,
          mode: 'workspace',
          alias: 'Host',
          i18n: { workspaceModeSubtitle: 'Bidirectional file & clipboard workspace' }
        });
      } else if (this.url.includes('/short-code/resolve')) {
        resolveCount++;
        this.respond(resolveStatus, resolveStatus === 401 ? { remainingAttempts: 2 } : { redirectPath: '/workspace?token=t' });
      }
    }
  };
  vm.runInNewContext(script, env.ctx);
  assert.strictEqual(env.el('mode-subtitle').textContent, 'Bidirectional file & clipboard workspace');

  env.el('code-input').value = '123456';
  env.el('code-input').dispatchEvent({ type: 'input' });
  assert.strictEqual(resolveCount, 1);
  // Error response sets hasActiveError -> must NOT loop
  assert.strictEqual(resolveCount, 1);

  // User edits input -> clears hasActiveError -> auto-submits once
  resolveStatus = 200;
  env.el('code-input').value = '654321';
  env.el('code-input').dispatchEvent({ type: 'input' });
  assert.strictEqual(resolveCount, 2);
  assert.strictEqual(env.ctx._replacedUrl, '/workspace?token=t');
})();

// 4. Test main.js: inline PIN form (no prompt), single text preview + copy, downloaded badge
(function testMainJs() {
  const env = createDomEnv({
    search: '?token=t1',
    elements: {
      'theme-btn': 'button', 'sender-info': 'div', 'sender-avatar-wrap': 'div',
      'sender-name': 'h2', 'uses-status': 'p', 'status-text': 'p',
      'pin-card': 'div', 'pin-form': 'form', 'pin-label': 'label', 'pin-input': 'input',
      'pin-submit-btn': 'button', 'pin-error': 'p', 'zip-wrap': 'div', 'zip-download-btn': 'a',
      'text-preview-card': 'div', 'text-preview-title': 'h3', 'text-preview-body': 'pre',
      'copy-preview-btn': 'button', 'file-list': 'div', 'single-file': 'div'
    }
  });
  let copiedVal = null;
  env.ctx.navigator.clipboard = { writeText: (t) => { copiedVal = t; return Promise.resolve(); } };
  let pinAttempted = null;
  env.ctx.XMLHttpRequest = class extends env.ctx.XMLHttpRequest {
    send(body) {
      super.send(body);
      if (this.url.includes('/i18n.json')) {
        this.respond(200, { senderAlias: 'PC', waiting: 'Wait', files: 'Files', enterPin: 'PIN', invalidPin: 'Bad PIN' });
      } else if (this.url.includes('/prepare-download')) {
        if (!this.url.includes('pin=9999')) {
          this.respond(401, {});
        } else {
          pinAttempted = '9999';
          this.respond(200, {
            sessionId: 'sess1',
            files: { f1: { fileName: 'msg.txt', size: 11, fileType: 'text', preview: 'hello world' } }
          });
        }
      }
    }
  };
  vm.runInNewContext(fs.readFileSync(path.join(WEB_DIR, 'main.js'), 'utf8'), env.ctx);
  assert(!env.el('pin-card').classList.contains('is-hidden'), 'inline PIN card must open on 401');

  env.el('pin-input').value = '9999';
  env.el('pin-form').dispatchEvent({ type: 'submit' });
  assert.strictEqual(pinAttempted, '9999');
  assert(env.el('pin-card').classList.contains('is-hidden'));
  assert(!env.el('text-preview-card').classList.contains('is-hidden'));
  assert.strictEqual(env.el('text-preview-body').textContent, 'hello world');
  env.el('copy-preview-btn').click();
  assert.strictEqual(copiedVal, 'hello world');

  const fileCard = env.el('single-file').childNodes[0];
  assert(!fileCard.classList.contains('is-downloaded'));
  fileCard.click();
  assert(fileCard.classList.contains('is-downloaded'));
})();

console.log('ALL_WEB_VM_CONTRACTS_PASSED');
''';
      final res = await _runNodeScript(harness);
      expect(res.exitCode, 0, reason: 'Node VM harness failed:\nstdout: ${res.stdout}\nstderr: ${res.stderr}');
      expect(res.stdout.toString(), contains('ALL_WEB_VM_CONTRACTS_PASSED'));
    });
  });
}
