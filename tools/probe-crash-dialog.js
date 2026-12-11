(() => {
  const root = document.querySelector('.GenericConfirmDialog');
  if (!root) return 'no dialog';
  const out = [];
  const walk = (el, depth) => {
    if (depth > 14) return;
    const cs = getComputedStyle(el);
    const txt = [...el.childNodes].filter(n => n.nodeType === 3).map(n => n.textContent.trim()).join(' ').slice(0, 40);
    out.push(`${'  '.repeat(depth)}${el.tagName}.${(el.className && el.className.baseVal === undefined ? el.className : '').toString().trim().replace(/\s+/g, '.')}` +
      ` bg=${cs.backgroundColor} bimg=${cs.backgroundImage.slice(0, 40)} bd=${cs.borderTopWidth} ${cs.borderTopColor} rad=${cs.borderRadius} pad=${cs.padding} sh=${cs.boxShadow.slice(0, 40)} "${txt}"`);
    [...el.children].forEach(c => walk(c, depth + 1));
  };
  let top = root;
  while (top.parentElement && !top.matches('dialog')) top = top.parentElement;
  walk(top, 0);
  return out.join('\n');
})()
