/**
 * Minimal fetch client for the FastAPI backend.
 *
 * The base URL comes from EXPO_PUBLIC_API_URL (see .env.example). Expo inlines
 * EXPO_PUBLIC_* variables at bundle time, so restart `npx expo start` after
 * changing .env.
 */

import * as z from 'zod';

const rawBaseUrl = process.env.EXPO_PUBLIC_API_URL;

if (!rawBaseUrl) {
  console.warn(
    'EXPO_PUBLIC_API_URL is not set. Copy .env.example to .env and set it to your backend URL.',
  );
}

export const API_BASE_URL = (rawBaseUrl ?? '').replace(/\/+$/, '');

export class ApiError extends Error {
  constructor(
    public readonly status: number,
    public readonly body: unknown,
    message?: string,
  ) {
    super(message ?? `Request failed with status ${status}`);
    this.name = 'ApiError';
  }
}

type RequestOptions = Omit<RequestInit, 'body'> & {
  /** Serialized as JSON when provided. */
  body?: unknown;
  /** Appended as a query string; undefined values are skipped. */
  query?: Record<string, string | number | boolean | undefined>;
};

function buildUrl(path: string, query?: RequestOptions['query']): string {
  if (!API_BASE_URL) {
    throw new Error('EXPO_PUBLIC_API_URL is not configured.');
  }
  const url = `${API_BASE_URL}${path.startsWith('/') ? path : `/${path}`}`;
  if (!query) return url;

  const params = new URLSearchParams();
  for (const [key, value] of Object.entries(query)) {
    if (value !== undefined) params.append(key, String(value));
  }
  const qs = params.toString();
  return qs ? `${url}?${qs}` : url;
}

/** Corpul unui 422 de la FastAPI: câte o intrare pentru fiecare parametru invalid. */
const validationDetailSchema = z.array(
  z.object({ loc: z.array(z.union([z.string(), z.number()])), msg: z.string() }),
);

/**
 * 422 cu `detail.code = "budget_too_low"`: filtrele sunt corecte, dar nicio combinație de rețete nu
 * încape în buget. Aplicația arată atunci bugetul minim (vezi components/BudgetTooLowState).
 */
const budgetTooLowSchema = z.object({
  code: z.literal('budget_too_low'),
  message: z.string(),
  budget_ron: z.number(),
  min_budget_ron: z.number(),
  recipes: z.number(),
  servings: z.number().nullable(),
});

export type BudgetTooLow = z.infer<typeof budgetTooLowSchema>;

/** Detaliile bugetului prea mic, dacă eroarea e asta; altfel null. */
export function budgetTooLowOf(error: unknown): BudgetTooLow | null {
  if (!(error instanceof ApiError) || error.status !== 422) return null;
  const body = error.body;
  const detail = body && typeof body === 'object' && 'detail' in body ? body.detail : undefined;
  const parsed = budgetTooLowSchema.safeParse(detail);
  return parsed.success ? parsed.data : null;
}

/** `detail` ca text: mesajul direct (404), `detail.message` sau „store: String should match…” pentru un 422. */
function detailMessage(detail: unknown): string | undefined {
  if (typeof detail === 'string') return detail;
  if (detail && typeof detail === 'object' && 'message' in detail && typeof detail.message === 'string') {
    return detail.message;
  }
  const parsed = validationDetailSchema.safeParse(detail);
  if (!parsed.success) return undefined;
  // loc = ['query', 'store']: primul element e doar sursa.
  return parsed.data.map((e) => `${e.loc.slice(1).join('.')}: ${e.msg}`).join('\n');
}

export async function apiFetch<T>(path: string, options: RequestOptions = {}): Promise<T> {
  const { body, query, headers, ...init } = options;

  const response = await fetch(buildUrl(path, query), {
    ...init,
    headers: {
      Accept: 'application/json',
      ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
      ...headers,
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });

  const text = await response.text();
  let data: unknown = null;
  if (text) {
    try {
      data = JSON.parse(text);
    } catch {
      data = text;
    }
  }

  if (!response.ok) {
    // FastAPI puts error details under `detail`.
    const detail =
      data && typeof data === 'object' && 'detail' in data
        ? (data as { detail: unknown }).detail
        : undefined;
    throw new ApiError(response.status, data, detailMessage(detail));
  }

  return data as T;
}

export const api = {
  get: <T>(path: string, options?: Omit<RequestOptions, 'method' | 'body'>) =>
    apiFetch<T>(path, { ...options, method: 'GET' }),
  post: <T>(path: string, body?: unknown, options?: Omit<RequestOptions, 'method' | 'body'>) =>
    apiFetch<T>(path, { ...options, method: 'POST', body }),
  put: <T>(path: string, body?: unknown, options?: Omit<RequestOptions, 'method' | 'body'>) =>
    apiFetch<T>(path, { ...options, method: 'PUT', body }),
  patch: <T>(path: string, body?: unknown, options?: Omit<RequestOptions, 'method' | 'body'>) =>
    apiFetch<T>(path, { ...options, method: 'PATCH', body }),
  delete: <T>(path: string, options?: Omit<RequestOptions, 'method' | 'body'>) =>
    apiFetch<T>(path, { ...options, method: 'DELETE' }),
};
