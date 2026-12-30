/* bleedwire marketing page — small vanilla interactions, no dependencies. */
(function () {
  "use strict";

  /* ---------- accessible tabs ---------- */
  function initTabs(root) {
    var tabs = Array.prototype.slice.call(root.querySelectorAll('[role="tab"]'));
    if (!tabs.length) return;

    function select(tab, focus) {
      tabs.forEach(function (t) {
        var on = t === tab;
        t.setAttribute("aria-selected", on ? "true" : "false");
        t.tabIndex = on ? 0 : -1;
        var panel = document.getElementById(t.getAttribute("aria-controls"));
        if (panel) panel.hidden = !on;
      });
      if (focus) tab.focus();
    }

    tabs.forEach(function (tab, i) {
      tab.addEventListener("click", function () { select(tab, false); });
      tab.addEventListener("keydown", function (e) {
        var next = null;
        if (e.key === "ArrowRight" || e.key === "ArrowDown") next = tabs[(i + 1) % tabs.length];
        else if (e.key === "ArrowLeft" || e.key === "ArrowUp") next = tabs[(i - 1 + tabs.length) % tabs.length];
        else if (e.key === "Home") next = tabs[0];
        else if (e.key === "End") next = tabs[tabs.length - 1];
        if (next) {
          e.preventDefault();
          select(next, true);
        }
      });
    });
  }
  Array.prototype.forEach.call(document.querySelectorAll("[data-tabs]"), initTabs);

  /* ---------- copy buttons ---------- */
  function copyText(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text).catch(function () { return legacyCopy(text); });
    }
    return Promise.resolve(legacyCopy(text));
  }
  function legacyCopy(text) {
    try {
      var ta = document.createElement("textarea");
      ta.value = text;
      ta.setAttribute("readonly", "");
      ta.style.position = "fixed";
      ta.style.top = "-1000px";
      ta.style.opacity = "0";
      document.body.appendChild(ta);
      ta.select();
      var ok = document.execCommand("copy");
      document.body.removeChild(ta);
      return ok;
    } catch (err) {
      return false;
    }
  }
  Array.prototype.forEach.call(document.querySelectorAll("[data-copy]"), function (btn) {
    var label = btn.querySelector(".copy");
    var timer = null;
    btn.addEventListener("click", function (e) {
      e.preventDefault();
      copyText(btn.getAttribute("data-copy") || "");
      btn.setAttribute("data-copied", "");
      if (label) label.textContent = "copied";
      if (timer) clearTimeout(timer);
      timer = setTimeout(function () {
        btn.removeAttribute("data-copied");
        if (label) label.textContent = "copy";
      }, 1500);
    });
  });

  /* ---------- hero wirefield: a slow graph of wires and arriving pulses ---------- */
  (function wirefield() {
    var canvas = document.getElementById("wirefield");
    if (!canvas || !canvas.getContext) return;
    var ctx = canvas.getContext("2d");
    var host = canvas.parentElement;
    var reduce = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    var w = 0, h = 0, dpr = 1, nodes = [], edges = [], pulses = [];
    var raf = null, running = true;

    // small deterministic PRNG so the field is the same on every load
    var seed = 0x9e3779b9;
    function rand() {
      seed ^= seed << 13; seed >>>= 0;
      seed ^= seed >>> 17;
      seed ^= seed << 5; seed >>>= 0;
      return seed / 4294967296;
    }

    function build() {
      var count = w < 640 ? 16 : 34;
      nodes = [];
      edges = [];
      pulses = [];
      for (var i = 0; i < count; i++) {
        nodes.push({
          x: rand() * w,
          y: rand() * h,
          vx: (rand() - 0.5) * 0.16,
          vy: (rand() - 0.5) * 0.16,
          r: rand() < 0.18 ? 2.1 : 1.2
        });
      }
      // connect each node to its two nearest neighbours
      var seen = {};
      nodes.forEach(function (a, i) {
        var dists = nodes.map(function (b, j) {
          return { j: j, d: Math.hypot(a.x - b.x, a.y - b.y) };
        }).filter(function (o) { return o.j !== i; });
        dists.sort(function (p, q) { return p.d - q.d; });
        dists.slice(0, 2).forEach(function (o) {
          var key = i < o.j ? i + "-" + o.j : o.j + "-" + i;
          if (seen[key]) return;
          seen[key] = true;
          edges.push({ a: i, b: o.j });
        });
      });
      for (var p = 0; p < (w < 640 ? 4 : 8); p++) spawnPulse(true);
    }

    function spawnPulse(initial) {
      if (!edges.length) return;
      var e = edges[Math.floor(rand() * edges.length)];
      pulses.push({
        a: e.a, b: e.b,
        t: initial ? rand() : 0,
        speed: 0.0025 + rand() * 0.005,
        size: rand() < 0.25 ? 2.3 : 1.6
      });
    }

    function resize() {
      var rect = host.getBoundingClientRect();
      w = Math.max(1, Math.round(rect.width));
      h = Math.max(1, Math.round(rect.height));
      dpr = Math.min(2, window.devicePixelRatio || 1);
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      build();
      if (reduce) draw(0);
      canvas.classList.add("is-on");
    }

    function draw(dt) {
      ctx.clearRect(0, 0, w, h);

      // faint wires
      ctx.lineWidth = 1;
      edges.forEach(function (e) {
        var a = nodes[e.a], b = nodes[e.b];
        if (!a || !b) return;
        var grad = ctx.createLinearGradient(a.x, a.y, b.x, b.y);
        grad.addColorStop(0, "rgba(220,31,58,0.03)");
        grad.addColorStop(0.5, "rgba(220,31,58,0.16)");
        grad.addColorStop(1, "rgba(220,31,58,0.03)");
        ctx.strokeStyle = grad;
        ctx.beginPath();
        ctx.moveTo(a.x, a.y);
        ctx.lineTo(b.x, b.y);
        ctx.stroke();
      });

      // nodes
      nodes.forEach(function (n) {
        if (!reduce) {
          n.x += n.vx * dt;
          n.y += n.vy * dt;
          if (n.x < 0) { n.x = 0; n.vx *= -1; }
          if (n.x > w) { n.x = w; n.vx *= -1; }
          if (n.y < 0) { n.y = 0; n.vy *= -1; }
          if (n.y > h) { n.y = h; n.vy *= -1; }
        }
        ctx.beginPath();
        ctx.arc(n.x, n.y, n.r, 0, Math.PI * 2);
        ctx.fillStyle = n.r > 1.5 ? "rgba(255,66,88,0.55)" : "rgba(220,31,58,0.3)";
        ctx.fill();
      });

      // pulses travel the wires toward lower-ranked nodes
      if (!reduce) {
        pulses.forEach(function (p) {
          p.t += p.speed * dt * 16;
        });
        pulses = pulses.filter(function (p) {
          if (p.t >= 1) { spawnPulse(false); return false; }
          return true;
        });
      }
      pulses.forEach(function (p) {
        var a = nodes[p.a], b = nodes[p.b];
        if (!a || !b) return;
        var x = a.x + (b.x - a.x) * p.t;
        var y = a.y + (b.y - a.y) * p.t;
        var glow = ctx.createRadialGradient(x, y, 0, x, y, 9);
        glow.addColorStop(0, "rgba(255,66,88,0.55)");
        glow.addColorStop(1, "rgba(255,66,88,0)");
        ctx.fillStyle = glow;
        ctx.beginPath();
        ctx.arc(x, y, 9, 0, Math.PI * 2);
        ctx.fill();
        ctx.beginPath();
        ctx.arc(x, y, p.size, 0, Math.PI * 2);
        ctx.fillStyle = "#ff4258";
        ctx.fill();
      });
    }

    var last = 0;
    function loop(ts) {
      if (!running) return;
      if (!last) last = ts;
      var dt = Math.min(40, ts - last) / 16.67;
      last = ts;
      draw(dt);
      raf = window.requestAnimationFrame(loop);
    }

    resize();
    window.addEventListener("resize", function () {
      if (raf) window.cancelAnimationFrame(raf);
      resize();
      if (reduce) { draw(0); return; }
      last = 0;
      if (running) raf = window.requestAnimationFrame(loop);
    });

    if (!reduce) {
      raf = window.requestAnimationFrame(loop);
      document.addEventListener("visibilitychange", function () {
        if (document.hidden) {
          running = false;
          if (raf) window.cancelAnimationFrame(raf);
        } else if (!running) {
          running = true;
          last = 0;
          if (w) raf = window.requestAnimationFrame(loop);
        }
      });
    }
  })();
})();
