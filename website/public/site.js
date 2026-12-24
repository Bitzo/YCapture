const slider = document.querySelector('#opacity')
function updatePin() {
  document.querySelector('.pinned').style.opacity = slider.value / 100
  document.querySelector('output').value = slider.value + '%'
}
slider.addEventListener('input', updatePin)
updatePin()
const clamp = (value, min, max) => Math.min(max, Math.max(min, value))

function enableDemo(box, isSelection) {
  const stage = box.parentElement
  const resetButton = stage.querySelector('.reset')
  const bar = stage.querySelector('.bar')
  const dimensions = box.querySelector('b')
  let drag

  function reset() {
    box.style.cssText = ''
    if (isSelection) {
      bar.style.left = ''
      dimensions.textContent = '576 × 576'
    } else {
      slider.value = slider.defaultValue
      updatePin()
    }
  }

  function bounds() {
    const area = stage.getBoundingClientRect()
    const rect = box.getBoundingClientRect()
    return {
      x: rect.left - area.left, y: rect.top - area.top,
      w: rect.width, h: rect.height, width: area.width, height: area.height,
      bottom: isSelection ? area.height * .88 - 9 : area.height - 6
    }
  }

  function change(start, dx, dy, edge) {
    let { x, y, w, h, width, height, bottom } = start
    if (!edge) {
      x = clamp(x + dx, 6, width - w - 6)
      y = clamp(y + dy, 6, bottom - h)
    } else {
      if (edge.includes('w')) {
        const next = clamp(x + dx, 6, x + w - 120)
        w += x - next
        x = next
      }
      if (edge.includes('n')) {
        const next = clamp(y + dy, 6, y + h - 74)
        h += y - next
        y = next
      }
      if (edge.includes('e')) w = clamp(w + dx, 120, width - x - 6)
      if (edge.includes('s')) h = clamp(h + dy, 74, bottom - y)
    }
    Object.assign(box.style, {position:'absolute', transform:'none', left:x+'px', top:y+'px'})
    if (!isSelection) return
    box.style.width = w + 'px'
    box.style.height = h + 'px'
    const half = bar.offsetWidth / 2 + 5
    bar.style.left = clamp(x + w / 2, half, width - half) + 'px'
    // The sample wallpaper represents a 2160 × 720 desktop.
    dimensions.textContent = Math.round(w * 720 / height) + ' × ' + Math.round(h * 720 / height)
  }

  box.classList.add('interactive')
  resetButton.hidden = false
  resetButton.addEventListener('click', reset)
  box.addEventListener('pointerdown', event => {
    if (!event.isPrimary || event.button !== 0) return
    drag = {id:event.pointerId, x:event.clientX, y:event.clientY,
      edge:event.target.dataset.edge, start:bounds()}
    box.setPointerCapture(event.pointerId)
  })
  box.addEventListener('pointermove', event => {
    if (drag?.id === event.pointerId) {
      change(drag.start, event.clientX - drag.x, event.clientY - drag.y, drag.edge)
    }
  })
  box.addEventListener('lostpointercapture', () => { drag = null })
  box.addEventListener('keydown', event => {
    if (event.key === 'Escape') return reset()
    const delta = {ArrowLeft:[-6,0],ArrowRight:[6,0],ArrowUp:[0,-6],ArrowDown:[0,6]}[event.key]
    if (!delta) return
    event.preventDefault()
    change(bounds(), ...delta, isSelection && event.shiftKey ? 'se' : '')
  })
  new ResizeObserver(() => {
    if (!box.style.left) return
    const opacity = slider.value
    reset()
    slider.value = opacity
    updatePin()
  }).observe(stage)
}

enableDemo(document.querySelector('.frame'), true)
enableDemo(document.querySelector('.pinned'), false)

if ('IntersectionObserver' in window && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
  const observer = new IntersectionObserver(entries => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue
      entry.target.classList.add('reveal')
      observer.unobserve(entry.target)
    }
  })
  document.querySelectorAll('main section:not(.hero) > h2, article, .demo, .modes, .delivery')
    .forEach(element => observer.observe(element))
}

const preview = document.querySelector('dialog')
const fullImage = preview.querySelector('img')
preview.addEventListener('click', event => {
  if (event.target !== fullImage) preview.close()
})
for (const card of document.querySelectorAll('article')) {
  const image = card.querySelector('img')
  const open = document.createElement('button')
  open.type = 'button'
  open.className = 'zoom'
  open.setAttribute('aria-haspopup', 'dialog')
  open.setAttribute('aria-label', (document.documentElement.lang === 'en' ? 'Enlarge ' : '放大查看') + image.alt)
  card.append(open)
  open.addEventListener('click', () => {
    fullImage.src = image.src
    fullImage.alt = image.alt
    preview.showModal()
  })
}
