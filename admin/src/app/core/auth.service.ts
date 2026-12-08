import { HttpClient, HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { Injectable, inject, signal } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { Observable, catchError, finalize, firstValueFrom, map, shareReplay, switchMap, throwError } from 'rxjs';

import { API } from './api.service';
import { Me, Tokens } from './models';

const ACCESS = 'fs_admin_access';
const REFRESH = 'fs_admin_refresh';

/**
 * Admin session. Tokens live in sessionStorage: closing the browser tab ends
 * the admin session, which is the safer default for a super-admin console.
 */
@Injectable({ providedIn: 'root' })
export class AuthService {
  private readonly http = inject(HttpClient);
  private readonly router = inject(Router);
  private refreshing$: Observable<string> | null = null;

  readonly me = signal<Me | null>(null);

  get accessToken(): string | null {
    return sessionStorage.getItem(ACCESS);
  }

  get hasRefreshToken(): boolean {
    return sessionStorage.getItem(REFRESH) !== null;
  }

  private store(tokens: Tokens): void {
    sessionStorage.setItem(ACCESS, tokens.access_token);
    sessionStorage.setItem(REFRESH, tokens.refresh_token);
  }

  private clear(): void {
    sessionStorage.removeItem(ACCESS);
    sessionStorage.removeItem(REFRESH);
    this.me.set(null);
  }

  async login(phone: string, password: string): Promise<void> {
    const tokens = await firstValueFrom(this.http.post<Tokens>(`${API}/auth/login`, { phone, password }));
    this.store(tokens);
    const me = await firstValueFrom(this.http.get<Me>(`${API}/me`));
    if (!me.is_platform_admin) {
      await this.logout(false);
      throw new Error('У этого аккаунта нет прав администратора платформы');
    }
    this.me.set(me);
  }

  /** Restores the session after a page reload. */
  async restore(): Promise<boolean> {
    if (this.me()) return true;
    if (!this.accessToken) return false;
    try {
      const me = await firstValueFrom(this.http.get<Me>(`${API}/me`));
      if (!me.is_platform_admin) {
        this.clear();
        return false;
      }
      this.me.set(me);
      return true;
    } catch {
      this.clear();
      return false;
    }
  }

  /** One refresh at a time; parallel 401s wait for the same request. */
  refresh(): Observable<string> {
    if (!this.refreshing$) {
      const refreshToken = sessionStorage.getItem(REFRESH);
      this.refreshing$ = this.http.post<Tokens>(`${API}/auth/refresh`, { refresh_token: refreshToken }).pipe(
        map((tokens) => {
          this.store(tokens);
          return tokens.access_token;
        }),
        finalize(() => (this.refreshing$ = null)),
        shareReplay(1),
      );
    }
    return this.refreshing$;
  }

  async logout(navigate = true): Promise<void> {
    const refreshToken = sessionStorage.getItem(REFRESH);
    if (refreshToken) {
      try {
        await firstValueFrom(this.http.post(`${API}/auth/logout`, { refresh_token: refreshToken }));
      } catch {
        // Local logout is what matters.
      }
    }
    this.clear();
    if (navigate) await this.router.navigateByUrl('/login');
  }

  /** Called when the session can no longer be refreshed. */
  expire(): void {
    this.clear();
    void this.router.navigateByUrl('/login');
  }
}

export const authInterceptor: HttpInterceptorFn = (req, next) => {
  const auth = inject(AuthService);
  if (!req.url.startsWith(API) || req.url.startsWith(`${API}/auth/`)) return next(req);

  const send = (token: string | null) =>
    next(token ? req.clone({ setHeaders: { Authorization: `Bearer ${token}` } }) : req);

  return send(auth.accessToken).pipe(
    catchError((err: unknown) => {
      if (!(err instanceof HttpErrorResponse) || err.status !== 401) return throwError(() => err);
      const code = (err.error as { error?: { code?: string } } | null)?.error?.code;
      if ((code === 'token_expired' || code === 'token_invalid') && auth.hasRefreshToken) {
        return auth.refresh().pipe(
          switchMap((token) => send(token)),
          catchError((refreshErr: unknown) => {
            auth.expire();
            return throwError(() => refreshErr);
          }),
        );
      }
      auth.expire();
      return throwError(() => err);
    }),
  );
};

export const adminGuard: CanActivateFn = async () => {
  const auth = inject(AuthService);
  const router = inject(Router);
  return (await auth.restore()) ? true : router.parseUrl('/login');
};
