// Only an explicit language switch changes the preference for future visits.
const switcher = document.querySelector('.lang')
switcher.addEventListener('click', () => {
  try { localStorage.setItem('ycapture.language', switcher.lang.split('-')[0]) } catch {}
})
if (location.protocol === 'file:') {
  for (const link of document.links) {
    if (link.protocol === 'file:' && link.pathname.endsWith('/')) link.pathname += 'index.html'
  }
}
