import type { NextRequest } from 'next/server';
import { redirect } from 'next/navigation';

// Legacy auth destinations forward to the sign-in page, keeping returnTo and other params.
export function GET(request: NextRequest) {
  redirect(`/signin${request.nextUrl.search}`);
}
