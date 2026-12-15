/* ============================================================
   Plus Digital — site behaviour (language, nav, request forms)
   ============================================================ */
(function () {
  "use strict";

  var SUPABASE_URL = "https://rvsjckagzjismlrhveso.supabase.co";
  var SUPABASE_KEY = "sb_publishable_hB_Df_Z8Rm5HhSyVLEFDGQ__EZ8Gbg7";

  /* ---------------- language toggle ---------------- */
  var langBtn = document.getElementById("langBtn");
  var translatable = [];

  function collect() {
    translatable = [];
    document.querySelectorAll("[data-en]").forEach(function (el) {
      if (!el.dataset.arText) el.dataset.arText = el.textContent;
      translatable.push(el);
    });
    document.querySelectorAll("[data-en-ph]").forEach(function (el) {
      if (!el.dataset.arPh) el.dataset.arPh = el.getAttribute("placeholder") || "";
      translatable.push(el);
    });
  }

  function setLang(lang) {
    var en = lang === "en";
    document.documentElement.lang = en ? "en" : "ar";
    document.documentElement.dir = en ? "ltr" : "rtl";
    document.body.classList.toggle("en", en);
    translatable.forEach(function (el) {
      if (el.hasAttribute("data-en")) {
        el.textContent = en ? el.getAttribute("data-en") : el.dataset.arText;
      } else {
        el.setAttribute("placeholder", en ? el.getAttribute("data-en-ph") : el.dataset.arPh);
      }
    });
    if (langBtn) langBtn.textContent = en ? "عربي" : "EN";
    try { localStorage.setItem("pd_lang", lang); } catch (e) {}
  }

  if (langBtn) {
    langBtn.addEventListener("click", function () {
      setLang(document.documentElement.lang === "en" ? "ar" : "en");
    });
  }

  /* ---------------- mobile nav ---------------- */
  var burger = document.getElementById("burger");
  var nav = document.getElementById("nav");
  if (burger && nav) {
    burger.addEventListener("click", function () {
      var open = nav.classList.toggle("open");
      burger.setAttribute("aria-expanded", open ? "true" : "false");
    });
    nav.querySelectorAll("a").forEach(function (a) {
      a.addEventListener("click", function () {
        nav.classList.remove("open");
        burger.setAttribute("aria-expanded", "false");
      });
    });
  }

  /* ---------------- forms ---------------- */
  function digits(s) { return String(s || "").replace(/\D/g, ""); }

  function submitRequest(fn, payload, msgEl, btn) {
    var labels = {
      ar: {
        sending: "بنبعت…",
        ok: "وصلنا طلبك ✅ هنكلمك على واتساب في أقرب وقت.",
        bad: "اكتب الاسم والمحافظة ورقم التليفون والواتس صح.",
        fail: "حصلت مشكلة في الإرسال. جرّب تاني أو ابعتلنا على واتساب."
      },
      en: {
        sending: "Sending…",
        ok: "Got it ✅ We'll message you on WhatsApp shortly.",
        bad: "Please fill in your name, governorate, phone and WhatsApp number.",
        fail: "Something went wrong. Try again or message us on WhatsApp."
      }
    }[document.documentElement.lang === "en" ? "en" : "ar"];

    msgEl.className = "form-msg";
    msgEl.textContent = "";
    btn.disabled = true;
    var oldLabel = btn.textContent;
    btn.textContent = labels.sending;

    fetch(SUPABASE_URL + "/rest/v1/rpc/" + fn, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "apikey": SUPABASE_KEY,
        "Authorization": "Bearer " + SUPABASE_KEY
      },
      body: JSON.stringify({ p: payload })
    })
      .then(function (r) { return r.json().catch(function () { return null; }); })
      .then(function (res) {
        if (res && res.ok) {
          msgEl.className = "form-msg ok";
          msgEl.textContent = labels.ok;
          btn.closest("form").reset();
        } else {
          msgEl.className = "form-msg err";
          msgEl.textContent = (res && res.error === "name") || (res && res.error === "phone") ? labels.bad : labels.fail;
        }
      })
      .catch(function () {
        msgEl.className = "form-msg err";
        msgEl.textContent = labels.fail;
      })
      .then(function () {
        btn.disabled = false;
        btn.textContent = oldLabel;
      });
  }

  function wire(formId, fn, msgId, govKey, waKey) {
    var form = document.getElementById(formId);
    var msg = document.getElementById(msgId);
    if (!form || !msg) return;
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      var btn = form.querySelector('button[type="submit"]');
      var f = form.elements;
      if (f.website && f.website.value) { msg.className = "form-msg ok"; msg.textContent = "…"; return; }
      if (!f.name.value.trim() || !f.gov.value || digits(f.phone.value).length < 8 || digits(f.wa.value).length < 8) {
        msg.className = "form-msg err";
        msg.textContent = document.documentElement.lang === "en"
          ? "Please fill in your name, governorate, phone and WhatsApp number."
          : "اكتب الاسم والمحافظة ورقم التليفون والواتس صح.";
        return;
      }
      var payload = { name: f.name.value.trim(), phone: f.phone.value.trim() };
      payload[govKey] = f.gov.value;          /* المحافظة */
      payload[waKey] = f.wa.value.trim();     /* رقم الواتس */
      submitRequest(fn, payload, msg, btn);
    });
  }

  /* المحافظة بتتخزن في business (طلب نظام) / city (تقديم وكيل)
     ورقم الواتس في kind (طلب نظام) / clients (تقديم وكيل) */
  wire("systemForm", "pd_submit_system", "systemMsg", "business", "kind");
  wire("agentForm", "pd_submit_agent", "agentMsg", "city", "clients");

  /* ---------------- boot ---------------- */
  collect();
  var saved = null;
  try { saved = localStorage.getItem("pd_lang"); } catch (e) {}
  if (saved === "en") setLang("en");
})();
