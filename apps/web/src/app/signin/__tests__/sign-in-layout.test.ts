import { drawerTopRatio, missingRowsOffset, SIGN_IN_METHODS } from '../sign-in-layout';

describe('sign-in drawer geometry (LYB-432)', () => {
  it('offers only Apple today', () => {
    expect(SIGN_IN_METHODS).toEqual(['apple']);
  });

  it('lowers the drawer by one 44px row per missing method on the 390x844 drawing', () => {
    expect(drawerTopRatio(3) * 844).toBeCloseTo(540);
    expect(drawerTopRatio(2) * 844).toBeCloseTo(584);
    expect(drawerTopRatio(1) * 844).toBeCloseTo(628);
    expect(drawerTopRatio() * 844).toBeCloseTo(628);
  });

  it('returns to the drawing geometry once all three methods ship', () => {
    expect(missingRowsOffset(3)).toBe(0);
    expect(missingRowsOffset(1)).toBe(88);
    expect(missingRowsOffset(4)).toBe(0);
  });
});
