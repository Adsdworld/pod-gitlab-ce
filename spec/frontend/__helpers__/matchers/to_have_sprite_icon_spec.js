describe('custom matcher toHaveSpriteIcon', () => {
  const createElement = (html) => {
    const el = document.createElement('div');
    el.innerHTML = html;
    return el;
  };

  const icon = (name) =>
    `<svg data-testid="${name}-icon"><use href="/assets/icons.svg#${name}"></use></svg>`;

  it('blows up if iconName is missing', () => {
    expect(() => {
      expect(createElement(icon('check'))).toHaveSpriteIcon();
    }).toThrow('toHaveSpriteIcon is missing iconName argument!');
  });

  it('blows up if actual is not a DOM element', () => {
    expect(() => {
      expect({}).toHaveSpriteIcon('check');
    }).toThrow('[object Object] is not a DOM element!');
  });

  it('passes if the element contains the sprite icon', () => {
    expect(createElement(icon('check'))).toHaveSpriteIcon('check');
  });

  it('fails if the element does not contain the sprite icon', () => {
    expect(createElement(icon('close'))).not.toHaveSpriteIcon('check');
  });

  it('lists the icons that the element contains in the failure message', () => {
    expect(() => {
      expect(createElement(`${icon('close')}${icon('pencil')}`)).toHaveSpriteIcon('check');
    }).toThrow('does not contain the sprite icon "check"! (only found "close","pencil")');
  });

  it('fails if the element contains no icons', () => {
    expect(() => {
      expect(createElement('<span></span>')).toHaveSpriteIcon('check');
    }).toThrow(/^<div><span><\/span><\/div> does not contain the sprite icon "check"!$/);
  });
});
