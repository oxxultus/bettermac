const preview = document.querySelector('#preview');
const modes = document.querySelectorAll('[data-image]');
const descriptions = {
  notch: preview.alt,
  'notch-light': '라이트 노치에서 여섯 기능과 잠자기 방지 타이머를 펼친 예시',
  popup: '전체 카드에서 배터리와 팬, 잠자기 방지, 밝기, 네트워크를 제어하는 예시',
};
document.querySelector('figcaption').hidden = false;
for (const button of modes) {
  button.addEventListener('click', () => {
    const name = button.dataset.image;
    preview.src = 'assets/' + name + '.png';
    preview.alt = descriptions[name];
    for (const mode of modes) mode.setAttribute('aria-pressed', mode === button);
  });
}
const copy = document.querySelector('#copy');
const commands = document.querySelector('#commands');
let timer;
copy.hidden = false;
copy.addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText(commands.textContent);
    copy.textContent = '복사 완료';
  } catch {
    const range = document.createRange();
    range.selectNodeContents(commands);
    const selection = window.getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
    copy.textContent = '선택한 명령어를 복사하세요';
  }
  document.querySelector('#result').textContent = copy.textContent;
  clearTimeout(timer);
  timer = setTimeout(() => { copy.textContent = '명령어 복사'; }, 3500);
});

const sizePicker = document.querySelector('.sizes');
const sizes = sizePicker.querySelectorAll('button');
const samples = document.querySelectorAll('[data-sample]');
sizePicker.hidden = false;
for (const button of sizes) {
  button.addEventListener('click', () => {
    for (const size of sizes) size.setAttribute('aria-pressed', size === button);
    for (const sample of samples) sample.hidden = sample.dataset.sample !== button.dataset.size;
  });
}
