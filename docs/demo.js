const example = document.querySelector('.example')
const destination = document.querySelector('#destination')
const tab = document.querySelector('.tab')
const receipt = document.querySelector('#receipt')
const state = document.querySelector('#state')
const file = document.querySelector('#file')
const copy = document.querySelector('#copy')

function syncFolder() {
  tab.textContent = destination.value
  receipt.textContent = destination.value + ' / INV-0428.pdf'
}
destination.addEventListener('change', syncFolder)
syncFolder()
file.addEventListener('click', () => {
  const filed = example.classList.toggle('filed')
  syncFolder()
  destination.hidden = filed
  receipt.hidden = !filed
  state.textContent = filed ? 'Example · Searchable copy filed' : 'Example · 1 scan waiting'
  file.textContent = filed ? 'Try again ↺' : 'File bill →'
})

copy.addEventListener('click', async () => {
  const code = document.querySelector('code')
  try {
    await navigator.clipboard.writeText(code.textContent)
    copy.textContent = 'Copied ✓'
  } catch {
    const selection = window.getSelection()
    selection.selectAllChildren(code)
    copy.textContent = 'Use ⌘C or Ctrl+C'
  }
  window.setTimeout(() => { copy.textContent = 'Copy commands' }, 2600)
})
