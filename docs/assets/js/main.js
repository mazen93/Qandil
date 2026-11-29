// ── Language ──────────────────────────────────────────
function setLang(lang) {
  document.body.classList.toggle('lang-en', lang === 'en');
  document.body.classList.toggle('lang-ar', lang === 'ar');
  document.documentElement.setAttribute('lang', lang);
  document.documentElement.setAttribute('dir', lang === 'ar' ? 'rtl' : 'ltr');
  document.getElementById('btn-en').classList.toggle('active', lang === 'en');
  document.getElementById('btn-ar').classList.toggle('active', lang === 'ar');
  document.querySelectorAll('img[data-en][data-ar]').forEach(function (img) {
    const targetSrc = img.getAttribute('data-' + lang);
    if (targetSrc && img.getAttribute('src') !== targetSrc) {
      img.setAttribute('src', targetSrc);
    }
  });
  localStorage.setItem('qandil-lang', lang);
}

// Restore saved language
(function () {
  const saved = localStorage.getItem('qandil-lang');
  if (saved === 'ar') setLang('ar');
})();

// ── Carousel ──────────────────────────────────────────
let currentSlide = 0;
const slides = document.querySelectorAll('.screen-img');
const dots = document.querySelectorAll('.dot');
let autoTimer;

function goSlide(n) {
  slides[currentSlide].classList.remove('active');
  dots[currentSlide].classList.remove('active');
  currentSlide = (n + slides.length) % slides.length;
  slides[currentSlide].classList.add('active');
  dots[currentSlide].classList.add('active');
}

function nextSlide() { goSlide(currentSlide + 1); }

function startAuto() { autoTimer = setInterval(nextSlide, 3200); }
function stopAuto()  { clearInterval(autoTimer); }

// Pause on hover
const carousel = document.querySelector('.phone-carousel');
if (carousel) {
  carousel.addEventListener('mouseenter', stopAuto);
  carousel.addEventListener('mouseleave', startAuto);
  carousel.addEventListener('focusin', stopAuto);
  carousel.addEventListener('focusout', startAuto);
}

startAuto();

// ── Intersection observer for card entrance ───────────
const cards = document.querySelectorAll('.feat-card, .promise-card, .scr-item');
const obs = new IntersectionObserver((entries) => {
  entries.forEach(e => {
    if (e.isIntersecting) {
      e.target.style.animation = 'fadeUp 0.5s ease both';
      obs.unobserve(e.target);
    }
  });
}, { threshold: 0.12 });

cards.forEach((c, i) => {
  c.style.animationDelay = (i * 0.06) + 's';
  obs.observe(c);
});

// Inject fadeUp keyframe
const style = document.createElement('style');
style.textContent = `
  @keyframes fadeUp {
    from { opacity: 0; transform: translateY(24px); }
    to   { opacity: 1; transform: translateY(0); }
  }
`;
document.head.appendChild(style);
