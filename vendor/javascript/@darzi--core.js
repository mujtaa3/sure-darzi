// @darzi/core@0.1.0 downloaded from https://ga.jspm.io/npm:@darzi/core@0.1.0/dist/index.js

const e=`0.1.0`,t=Object.freeze([`RTCPeerConnection`,`RTCDataChannel`,`RTCSessionDescription`,`RTCIceCandidate`]),n=Object.freeze({calls:120,windowMs:1e4}),r=64e3,i=3e4,a=6e4,o=2147483647,s=1e4,c=Symbol(`abandoned`),l=1e6,u=300,d=40,f=300,p=new TextEncoder,m=`allow-scripts`,h=[`default-src 'none'`,`script-src 'unsafe-inline'`,`style-src 'unsafe-inline'`,`img-src data:`,`font-src data:`,`form-action 'none'`,`webrtc 'block'`].join(`; `),g=``,_=`about:srcdoc`,v=`no-referrer`,y=`frame-src 'none'; ${h}`,b={INVALID_REQUEST:-32600,METHOD_NOT_FOUND:-32601,INTERNAL_ERROR:-32603,TIMEOUT:-32001,RATE_LIMITED:-32002},x=300,S=new Set([`__proto__`,`constructor`,`prototype`]),C=32,w=1e4,T=1e6;function E(e,t){if(t.aborted)return Promise.resolve(c);let n=Promise.resolve(e);return Promise.race([n,new Promise(e=>{let r=()=>e(c);t.addEventListener(`abort`,r,{once:!0});let i=()=>t.removeEventListener(`abort`,r);n.then(i,i)})])}function D(e,t){let n=new AbortController;if(e.aborted)return n.abort(e.reason),n.signal;let r=()=>{clearTimeout(i),n.abort(e.reason)},i=setTimeout(()=>{e.removeEventListener(`abort`,r),n.abort(new DOMException(`call timed out`,`TimeoutError`))},t);return e.addEventListener(`abort`,r),n.signal}function O(e){return e.lifetime.signal.aborted?`widget destroyed`:`timed out`}function k(e,t){if(e.length<=t)return e;let n=e.slice(0,t),r=n.charCodeAt(n.length-1);return r>=55296&&r<=56319?n.slice(0,-1):n}function A(e){return e.replace(/\r\n|[\r\n\u2028\u2029]/g,` `).replace(/[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/g,``).replace(/[\uD800-\uDFFF]/g,(e,t,n)=>{let r=e.charCodeAt(0),i=n.charCodeAt(r<=56319?t+1:t-1);return(r<=56319?i>=56320&&i<=57343:i>=55296&&i<=56319)?e:`�`})}function j(e){return typeof e==`number`&&Number.isInteger(e)&&e>=1&&e<1e6?e:void 0}function M(){return typeof crypto<`u`&&typeof crypto.randomUUID==`function`?crypto.randomUUID():`w_${Math.random().toString(36).slice(2)}${Date.now().toString(36)}`}function N(e){return e.replace(/<\/script/gi,`<\\/script`)}function P(e){return e.match(/\r\n|\r|\n/g)?.length??0}function F(e){return e.replace(/&/g,`&amp;`).replace(/"/g,`&quot;`).replace(/</g,`&lt;`)}function I(e){let t=e.createElement(`iframe`);t.style.display=`none`,e.documentElement.appendChild(t);try{let e=t.contentDocument;if(e===null)return!0;let n=e.createElement(`base`);return n.setAttribute(`href`,_),e.head.appendChild(n),e.baseURI===_}finally{t.remove()}}const L=`/**
 * The in-frame helper. It runs inside each widget frame, before the widget's
 * own code, and gives that code the \`darzi\` object.
 *
 * Plain browser JavaScript, not a module. \`npm run build\` copies this text
 * into src/frame-stub.ts as the string FRAME_STUB, because the frame has no
 * network and cannot load a file.
 *
 * ⚠️ NOT TRUSTED, AND NOT PART OF THE SECURITY MODEL. Widget code runs in the
 * same JavaScript world, so it can change or replace all of this. The host
 * checks every message itself.
 */
(function () {
  var port = null;      // our end of the channel, after it arrives
  var queue = [];       // messages sent before the channel is ready
  var pending = {};     // id -> { resolve, reject, timer }, for calls that wait for a reply
  var nextId = 1;

  // A backstop only. The host answers its own timeouts with an error, so this
  // fires only when no answer comes at all: the widget was destroyed during
  // the call, or the channel never opened. It is long on purpose, so that the
  // host's deadline (callTimeoutMs, 30 s by default) comes first. createRuntime
  // refuses a callTimeoutMs of 60 s or more. STUB_NO_ANSWER_MS in
  // src/consts/runtime.ts must match this value.
  var NO_ANSWER_MS = 60000;

  // Send one message to the host. Before the port arrives, keep the message in
  // \`queue\`; the port's listener below sends the queue, in order, when the port
  // comes. So widget code can call darzi at once, during the parse.
  function transmit(message) {
    if (port) { port.postMessage(message); } else { queue.push(message); }
  }

  // The whole in-frame API: the one object that widget code uses. It has three
  // methods, and each returns a promise. The prompt templates teach the model
  // these three, and nothing else.
  window.darzi = {
    /**
     * Ask the host for something. Returns a promise.
     *
     * You can call it before the channel is ready: the message waits in the
     * queue. The host can refuse the call, for example for an unknown name,
     * bad params or the rate limit. A refusal rejects the promise.
     */
    call: function (method, params) {
      return new Promise(function (resolve, reject) {
        var id = nextId++;
        var timer = setTimeout(function () {
          if (!pending[id]) { return; }
          delete pending[id];
          reject(new Error("no answer from the host"));
        }, NO_ANSWER_MS);
        pending[id] = { resolve: resolve, reject: reject, timer: timer };
        transmit({ jsonrpc: "2.0", id: id, method: method, params: params });
      });
    },

    /**
     * Save one small JSON value for this widget. loadState returns it when the
     * host renders the same saved widget again. The host limits the size and
     * can refuse, so handle a rejection as for any call.
     */
    saveState: function (value) {
      return window.darzi.call("darzi/saveState", { value: value });
    },

    /** Resolves with the saved value, or with null when nothing was saved. */
    loadState: function () {
      return window.darzi.call("darzi/loadState");
    }
  };

  // Tell the host when the widget's code throws, so that the host can show
  // what broke instead of an empty box. This is a notification: no id, and no
  // reply. The host checks each field again, because widget code can reach
  // this listener too.
  window.addEventListener("error", function (event) {
    var error = event.error;
    transmit({
      jsonrpc: "2.0",
      method: "darzi/fault",
      params: {
        message: String(event.message || "script error").slice(0, 300),
        // The error's type, when the thrown value has one, for example "TypeError".
        name: error && typeof error.name === "string" ? error.name.slice(0, 40) : undefined,
        // The browser's position, in lines of this whole document. The host
        // knows where the widget HTML starts, and changes this into a line of
        // the widget HTML.
        line: event.lineno,
        column: event.colno
      }
    });
  });

  window.addEventListener("unhandledrejection", function (event) {
    var reason = event.reason;
    var text = reason && reason.message ? reason.message : reason;
    transmit({
      jsonrpc: "2.0",
      method: "darzi/fault",
      // A failed promise has a reason but no position: nothing threw on a line.
      params: {
        message: ("unhandled rejection: " + String(text)).slice(0, 300),
        name: reason && typeof reason.name === "string" ? reason.name.slice(0, 40) : undefined
      }
    });
  });

  // The host page is two levels up. Directly above us is the warden: an outer
  // frame with no script, whose frame-src 'none' stops our navigation. We never
  // talk to the warden; the host reaches our window through it.
  var host = parent.parent;

  // Listen BEFORE we say "ready", so that we cannot miss the reply.
  window.addEventListener("message", function (event) {
    if (port) { return; }                     // accept one port for each load
    if (event.source !== host) { return; }    // and only from the host
    if (!event.data || event.data.darzi !== "port") { return; }

    var incoming = event.ports && event.ports[0];
    if (!incoming) { return; }

    port = incoming;
    port.onmessage = function (e) {
      var msg = e.data;
      if (!msg || typeof msg !== "object") { return; }

      // Find the waiting call by the reply's id. This is what JSON-RPC ids are for.
      var waiting = pending[msg.id];
      if (!waiting) { return; }
      delete pending[msg.id];
      clearTimeout(waiting.timer);

      if (msg.error) {
        waiting.reject(new Error(msg.error.message || "call failed"));
      } else {
        waiting.resolve(msg.result);
      }
    };

    while (queue.length) { port.postMessage(queue.shift()); }
  });

  // Say "ready" to the host. The target origin "*" is safe here, because the
  // message carries no data.
  host.postMessage({ darzi: "ready" }, "*");
})();
`;function R(e,t=[]){let n=`<!doctype html>
<html>
  <head>
    <meta http-equiv="Content-Security-Policy" content="${h}">
    <meta charset="utf-8">
    <script>/**
 * The in-frame helper. It runs inside each widget frame, before the widget's
 * own code, and gives that code the \`darzi\` object.
 *
 * Plain browser JavaScript, not a module. \`npm run build\` copies this text
 * into src/frame-stub.ts as the string FRAME_STUB, because the frame has no
 * network and cannot load a file.
 *
 * ⚠️ NOT TRUSTED, AND NOT PART OF THE SECURITY MODEL. Widget code runs in the
 * same JavaScript world, so it can change or replace all of this. The host
 * checks every message itself.
 */
(function () {
  var port = null;      // our end of the channel, after it arrives
  var queue = [];       // messages sent before the channel is ready
  var pending = {};     // id -> { resolve, reject, timer }, for calls that wait for a reply
  var nextId = 1;

  // A backstop only. The host answers its own timeouts with an error, so this
  // fires only when no answer comes at all: the widget was destroyed during
  // the call, or the channel never opened. It is long on purpose, so that the
  // host's deadline (callTimeoutMs, 30 s by default) comes first. createRuntime
  // refuses a callTimeoutMs of 60 s or more. STUB_NO_ANSWER_MS in
  // src/consts/runtime.ts must match this value.
  var NO_ANSWER_MS = 60000;

  // Send one message to the host. Before the port arrives, keep the message in
  // \`queue\`; the port's listener below sends the queue, in order, when the port
  // comes. So widget code can call darzi at once, during the parse.
  function transmit(message) {
    if (port) { port.postMessage(message); } else { queue.push(message); }
  }

  // The whole in-frame API: the one object that widget code uses. It has three
  // methods, and each returns a promise. The prompt templates teach the model
  // these three, and nothing else.
  window.darzi = {
    /**
     * Ask the host for something. Returns a promise.
     *
     * You can call it before the channel is ready: the message waits in the
     * queue. The host can refuse the call, for example for an unknown name,
     * bad params or the rate limit. A refusal rejects the promise.
     */
    call: function (method, params) {
      return new Promise(function (resolve, reject) {
        var id = nextId++;
        var timer = setTimeout(function () {
          if (!pending[id]) { return; }
          delete pending[id];
          reject(new Error("no answer from the host"));
        }, NO_ANSWER_MS);
        pending[id] = { resolve: resolve, reject: reject, timer: timer };
        transmit({ jsonrpc: "2.0", id: id, method: method, params: params });
      });
    },

    /**
     * Save one small JSON value for this widget. loadState returns it when the
     * host renders the same saved widget again. The host limits the size and
     * can refuse, so handle a rejection as for any call.
     */
    saveState: function (value) {
      return window.darzi.call("darzi/saveState", { value: value });
    },

    /** Resolves with the saved value, or with null when nothing was saved. */
    loadState: function () {
      return window.darzi.call("darzi/loadState");
    }
  };

  // Tell the host when the widget's code throws, so that the host can show
  // what broke instead of an empty box. This is a notification: no id, and no
  // reply. The host checks each field again, because widget code can reach
  // this listener too.
  window.addEventListener("error", function (event) {
    var error = event.error;
    transmit({
      jsonrpc: "2.0",
      method: "darzi/fault",
      params: {
        message: String(event.message || "script error").slice(0, 300),
        // The error's type, when the thrown value has one, for example "TypeError".
        name: error && typeof error.name === "string" ? error.name.slice(0, 40) : undefined,
        // The browser's position, in lines of this whole document. The host
        // knows where the widget HTML starts, and changes this into a line of
        // the widget HTML.
        line: event.lineno,
        column: event.colno
      }
    });
  });

  window.addEventListener("unhandledrejection", function (event) {
    var reason = event.reason;
    var text = reason && reason.message ? reason.message : reason;
    transmit({
      jsonrpc: "2.0",
      method: "darzi/fault",
      // A failed promise has a reason but no position: nothing threw on a line.
      params: {
        message: ("unhandled rejection: " + String(text)).slice(0, 300),
        name: reason && typeof reason.name === "string" ? reason.name.slice(0, 40) : undefined
      }
    });
  });

  // The host page is two levels up. Directly above us is the warden: an outer
  // frame with no script, whose frame-src 'none' stops our navigation. We never
  // talk to the warden; the host reaches our window through it.
  var host = parent.parent;

  // Listen BEFORE we say "ready", so that we cannot miss the reply.
  window.addEventListener("message", function (event) {
    if (port) { return; }                     // accept one port for each load
    if (event.source !== host) { return; }    // and only from the host
    if (!event.data || event.data.darzi !== "port") { return; }

    var incoming = event.ports && event.ports[0];
    if (!incoming) { return; }

    port = incoming;
    port.onmessage = function (e) {
      var msg = e.data;
      if (!msg || typeof msg !== "object") { return; }

      // Find the waiting call by the reply's id. This is what JSON-RPC ids are for.
      var waiting = pending[msg.id];
      if (!waiting) { return; }
      delete pending[msg.id];
      clearTimeout(waiting.timer);

      if (msg.error) {
        waiting.reject(new Error(msg.error.message || "call failed"));
      } else {
        waiting.resolve(msg.result);
      }
    };

    while (queue.length) { port.postMessage(queue.shift()); }
  });

  // Say "ready" to the host. The target origin "*" is safe here, because the
  // message carries no data.
  host.postMessage({ darzi: "ready" }, "*");
})();
<\/script>
${t.map(e=>`    <script>${N(e)}<\/script>\n`).join(``)}  </head>
  <body>
`,r=`
  </body>
</html>`,i=P(n)+1;return{html:n+e+`
  </body>
</html>`,bodyLines:{first:i,last:i+P(e)}}}function z(e){return`<!doctype html>
<html>
  <head>
    <meta http-equiv="Content-Security-Policy" content="${y}">
    <meta charset="utf-8">
    <base href="${_}">
    <style>
      html, body { margin: 0; height: 100%; }
      iframe { display: block; width: 100%; height: 100%; border: 0; }
    </style>
  </head>
  <body>
    <iframe
      sandbox="${m}"
      allow=""
      referrerpolicy="${v}"
      srcdoc="${F(e)}"
    ></iframe>
  </body>
</html>`}function B(e,t){return{jsonrpc:`2.0`,id:e,result:t}}function V(e,t,n){return{jsonrpc:`2.0`,id:e,error:{code:t,message:n}}}function H(e){if(typeof e!=`object`||!e)return null;let t=e;if(t.jsonrpc!==`2.0`)return null;let n=t.id;return typeof n==`number`||typeof n==`string`&&n.length<=300?n:null}function U(e){let t=H(e);if(t===null)return null;let n=e,r=n.method;return typeof r==`string`?{jsonrpc:`2.0`,id:t,method:r,params:n.params}:null}function W(e){if(typeof e!=`object`||!e)return null;let t=e;if(t.jsonrpc!==`2.0`||`id`in t)return null;let n=t.method;return typeof n==`string`?{jsonrpc:`2.0`,method:n,params:t.params}:null}function G(e,t,n,r){return t-e.start>=r&&(e.start=t,e.count=0),e.count+=1,e.count<=n}function K(e,t){return e.count===t+1}function q(e){let t=0,n=0,r=e=>{if(n+=e,n>1e6)throw RangeError(`too much data`)};function i(e,n){if(n>32)throw RangeError(`nested too deeply`);if(++t>1e4)throw RangeError(`too many values`);if(typeof e==`string`)return r(e.length),e;if(typeof e!=`object`||!e)return e;if(Array.isArray(e))return Array.from(e,e=>i(e,n+1));let a=Object.getPrototypeOf(e);if(a===Object.prototype||a===null){let t={};for(let a of Object.getOwnPropertyNames(e))S.has(a)||(r(a.length),t[a]=i(e[a],n+1));return t}if(e instanceof Date)return e;if(e instanceof RegExp)return r(e.source.length+e.flags.length),e;if(e instanceof ArrayBuffer)return r(e.byteLength),e;if(ArrayBuffer.isView(e)){if(!(e.buffer instanceof ArrayBuffer))throw RangeError(`unsupported value type`);return r(e.buffer.byteLength),e}if(typeof Blob<`u`&&e instanceof Blob){let t=typeof File<`u`&&e instanceof File?e.name.length:0;return r(e.size+e.type.length+t),e}throw RangeError(`unsupported value type`)}try{return{ok:!0,value:i(e,0)}}catch(e){return{ok:!1,reason:e instanceof Error?e.message:`invalid params`}}}function J(r){let i=/* @__PURE__ */ new Map;for(let e of r.capabilities){if(e.name.startsWith(`darzi/`))throw Error(`capability name "${e.name}" uses the reserved "darzi/" prefix`);if(i.has(e.name))throw Error(`capability "${e.name}" is registered twice`);i.set(e.name,e)}let a=[...r.forbiddenText??t];for(let e of a)if(typeof e!=`string`||e.length===0)throw Error(`forbiddenText entries must be non-empty strings`);let s=/* @__PURE__ */ new Map;for(let e of r.libraries??[]){if(s.has(e.name))throw Error(`library "${e.name}" is registered twice`);s.set(e.name,e.source)}let l=(e,t,n)=>{if(typeof t!=`number`||!Number.isInteger(t)||t<1||t>n)throw Error(`option "${e}" must be a whole number from 1 to ${n}`)};r.callTimeoutMs!==void 0&&l(`callTimeoutMs`,r.callTimeoutMs,59999),r.startTimeoutMs!==void 0&&l(`startTimeoutMs`,r.startTimeoutMs,o),r.stateLimitBytes!==void 0&&l(`stateLimitBytes`,r.stateLimitBytes,2**53-1),r.rateLimit!==void 0&&(l(`rateLimit.calls`,r.rateLimit.calls,2**53-1),l(`rateLimit.windowMs`,r.rateLimit.windowMs,o));let u=/* @__PURE__ */ new Set;function d(t){if(r.onAudit)try{r.onAudit({...t,version:e})}catch(e){console.error(`[darzi] onAudit threw:`,e)}}function f(e){if(!r.onWidgetFault){console.warn(`[darzi] widget ${e.widgetId} ${e.kind}:`,e.message);return}try{r.onWidgetFault(e)}catch(e){console.error(`[darzi] onWidgetFault threw:`,e)}}function h(e,t){let n=typeof t==`object`&&t?t:{},r=n.message,i={widgetId:e.id,kind:`script-error`,message:A(k(typeof r==`string`?r:`unknown error`,300))},a=n.name;if(typeof a==`string`){let e=k(a,40);/^[\w$.]+$/.test(e)&&(i.name=e)}let o=j(n.line),{first:s,last:c}=e.bodyLines;if(o!==void 0&&o>=s&&o<=c){i.line=o-s+1;let e=j(n.column);e!==void 0&&(i.column=e)}f(i)}let g=r.rateLimit??n,_=r.stateLimitBytes??64e3;function y(e){return D(e.lifetime.signal,r.callTimeoutMs??3e4)}async function x(e,t,n,i,a){let o=r=>(d({widgetId:e.id,method:n,decision:`refused`,reason:r}),V(t,b.INVALID_REQUEST,r)),s=()=>(d({widgetId:e.id,method:n,decision:`refused`,reason:O(e)}),V(t,b.TIMEOUT,`state operation timed out`));if(!r.store)return o(`no store configured`);try{if(n===`darzi/loadState`){d({widgetId:e.id,method:n,decision:`dispatched`});let i=await E(r.store.getState(e.id,a),a);return i===c?s():B(t,i===null?null:JSON.parse(i))}let l=q(i);if(!l.ok)return o(`state rejected: ${l.reason}`);let u=l.value?.value??null,f;try{f=JSON.stringify(u)??`null`}catch{return o(`state rejected: not JSON-serializable`)}let m=p.encode(f).length;return m>_?o(`state too large (${m} bytes > ${_})`):(d({widgetId:e.id,method:n,decision:`dispatched`}),await E(r.store.putState(e.id,f,a),a)===c?s():B(t,!0))}catch(r){return console.error(`[darzi] ${n} failed:`,r),d({widgetId:e.id,method:n,decision:`refused`,reason:`state operation failed`}),V(t,b.INTERNAL_ERROR,`state operation failed`)}}async function S(e,t){if(!G(e.rate,Date.now(),g.calls,g.windowMs)){K(e.rate,g.calls)&&d({widgetId:e.id,method:`(rate limit)`,decision:`refused`,reason:`over ${g.calls} messages in ${g.windowMs}ms`});let n=H(t);return n===null?null:V(n,b.RATE_LIMITED,`rate limited`)}let n=W(t);if(n!==null)return n.method===`darzi/fault`&&h(e,n.params),null;let r=U(t);if(r===null){d({widgetId:e.id,method:`(unparseable)`,decision:`refused`,reason:`malformed message`});let n=H(t);return n===null?null:V(n,b.INVALID_REQUEST,`method must be a string`)}if(r.method===`darzi/saveState`||r.method===`darzi/loadState`)return x(e,r.id,r.method,r.params,y(e));let a=i.get(r.method);if(a===void 0){let t=A(k(r.method,300));return d({widgetId:e.id,method:t,decision:`refused`,reason:`no such capability`}),V(r.id,b.METHOD_NOT_FOUND,`no such capability: ${t}`)}let o=q(r.params);if(!o.ok)return d({widgetId:e.id,method:r.method,decision:`refused`,reason:`params rejected: ${o.reason}`}),V(r.id,b.INVALID_REQUEST,`params rejected: ${o.reason}`);d({widgetId:e.id,method:r.method,decision:`dispatched`});let s=y(e);try{let t=await E(Promise.resolve(a.handler(o.value,{signal:s,widgetId:e.id})),s);if(t===c)return d({widgetId:e.id,method:r.method,decision:`refused`,reason:O(e)}),V(r.id,b.TIMEOUT,`capability timed out`);try{structuredClone(t)}catch(t){return console.error(`[darzi] capability "${r.method}" returned a value that cannot be sent to a widget:`,t),d({widgetId:e.id,method:r.method,decision:`refused`,reason:`result not cloneable`}),V(r.id,b.INTERNAL_ERROR,`capability returned a value that can't be sent to a widget`)}return B(r.id,t)}catch(t){return console.error(`[darzi] capability "${r.method}" threw:`,t),d({widgetId:e.id,method:r.method,decision:`refused`,reason:`capability failed`}),V(r.id,b.INTERNAL_ERROR,`capability failed`)}}function C(e,t,n){let i=n?.id??M();if(u.has(i))throw Error(`widget "${i}" is already rendered — destroy it before rendering it again`);let o=a.find(t=>e.includes(t));if(o!==void 0)throw d({widgetId:i,method:`(forbidden text)`,decision:`refused`,reason:`widget HTML contains "${o}"`}),Error(`widget refused: its HTML contains forbidden text "${o}" (a check for obvious misuse, not a containment control)`);if(!I(t.ownerDocument)){let e=`this page's CSP blocks the warden's <base>`;throw d({widgetId:i,method:`(host CSP)`,decision:`refused`,reason:e}),Error(`widget refused: ${e}, so the widget could read this page's URL. Add about: to your base-uri directive, for example base-uri 'self' about:`)}let c=(n?.libs??[]).map(e=>{let t=s.get(e);if(t===void 0)throw Error(`unknown library "${e}" — register it in createRuntime({ libraries })`);return t}),l=document.createElement(`iframe`);l.setAttribute(`sandbox`,m),l.setAttribute(`allow`,``),l.setAttribute(`referrerpolicy`,v);let p=R(e,c);l.srcdoc=z(p.html);let h={id:i,frame:l,port:null,lifetime:new AbortController,rate:{start:0,count:0},bodyLines:p.bodyLines},_={start:0,count:0},y=e=>{let t=l.contentWindow?.frames[0];if(t===void 0||e.source!==t||!G(_,Date.now(),g.calls,g.windowMs))return;let n=e.data;!n||n.darzi!==`ready`||(clearTimeout(C),b(t))};window.addEventListener(`message`,y);let b=e=>{x();let t=new MessageChannel;h.port=t.port1,t.port1.onmessage=e=>{S(h,e.data).then(e=>{e!==null&&t.port1.postMessage(e)}).catch(e=>{console.error(`[darzi] reply to widget ${h.id} failed:`,e)})},e.postMessage({darzi:`port`},`*`,[t.port2])},x=()=>{h.port&&(h.port.onmessage=null,h.port.close(),h.port=null)},C=setTimeout(()=>{h.port===null&&(window.removeEventListener(`message`,y),f({widgetId:i,kind:`never-started`,message:`widget did not complete its handshake`}))},r.startTimeoutMs??1e4);t.appendChild(l),u.add(i);let w=!1;return{id:i,frame:l,destroy(){w||(w=!0,u.delete(i),h.lifetime.abort(new DOMException(`widget destroyed`,`AbortError`)),clearTimeout(C),window.removeEventListener(`message`,y),x(),l.remove())}}}return{render:C}}function Y(){let e=/* @__PURE__ */ new Map,t=/* @__PURE__ */ new Map;return{list:async()=>[...e.values()].map(({id:e,title:t,updatedAt:n})=>({id:e,title:t,updatedAt:n})).sort((e,t)=>t.updatedAt-e.updatedAt),get:async t=>e.get(t)??null,put:async t=>{e.set(t.id,t)},delete:async n=>{e.delete(n),t.delete(n)},getState:async e=>t.get(e)??null,putState:async(e,n)=>{t.set(e,n)}}}export{t as DEFAULT_FORBIDDEN_TEXT,e as VERSION,J as createRuntime,Y as memoryStore};

