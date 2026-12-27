/** Sign-in methods the web app offers today; Google and email join this list when they ship. */
export const SIGN_IN_METHODS = ['apple'] as const;

/** Geometry from the 390x844 login drawing, which shows three method rows. */
export const DRAWING_VIEWPORT_HEIGHT = 844;
export const DRAWER_TOP_3_ROWS = 540;
export const FULL_METHOD_ROWS = 3;
export const ROW_PITCH = 44;

/** Pixels the form drops so its bottom edge stays put when method rows are missing. */
export function missingRowsOffset(rows: number = SIGN_IN_METHODS.length) {
  return ROW_PITCH * Math.max(0, FULL_METHOD_ROWS - rows);
}

/** Drawer top as a fraction of viewport height, scaled from the drawing. */
export function drawerTopRatio(rows: number = SIGN_IN_METHODS.length) {
  return (DRAWER_TOP_3_ROWS + missingRowsOffset(rows)) / DRAWING_VIEWPORT_HEIGHT;
}
