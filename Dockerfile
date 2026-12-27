# syntax=docker/dockerfile:1.7
FROM node:22-bookworm-slim AS node

FROM dunglas/frankenphp:1-php8.4
RUN install-php-extensions pdo_mysql zip intl bcmath
RUN apt-get update && apt-get install -y --no-install-recommends git unzip
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
RUN find /app -mindepth 1 -delete
RUN composer create-project laravel/laravel:^13.0 /app --no-interaction
WORKDIR /app
RUN composer require laravel/breeze:^2.4 --dev && php artisan breeze:install blade --no-interaction

COPY Desert_Fist_updated_source.zip /tmp/src.zip
RUN unzip -q /tmp/src.zip -d /tmp/src && cd /tmp/src/desert-fist && cp -r app database resources /app/ && cp routes/web.php /app/routes/web.php

COPY <<'EOF' /tmp/fix.php
<?php
function sub($f, $a, $b) {
    $s = file_get_contents($f);
    if (strpos($s, $a) === false) { fwrite(STDERR, "Fix failed: $f\n"); exit(1); }
    file_put_contents($f, str_replace($a, $b, $s));
}
$l = 'app/Http/Controllers/LoanController.php';
sub($l, "'private')", "'local')");
sub($l, '$d=$r->validate([\'rejection_reason\'', 'abort_unless($loan->status===\'Pending\',422);$d=$r->validate([\'rejection_reason\'');
sub('database/seeders/DatabaseSeeder.php', "Hash::make('ChangeMe123!')", "Hash::make((string)getenv('ADMIN_PASSWORD'))");
EOF
RUN php /tmp/fix.php

COPY <<'EOF' app/Http/Middleware/EnsureActive.php
<?php
namespace App\Http\Middleware;
use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
class EnsureActive {
    public function handle(Request $request, Closure $next) {
        if ($request->user() && ! $request->user()->is_active) {
            Auth::logout();
            $request->session()->invalidate();
            $request->session()->regenerateToken();
            return redirect()->route('login');
        }
        return $next($request);
    }
}
EOF

COPY <<'EOF' bootstrap/app.php
<?php
use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;

return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(web: __DIR__.'/../routes/web.php', commands: __DIR__.'/../routes/console.php', health: '/up')
    ->withMiddleware(function (Middleware $middleware) {
        $middleware->trustProxies(at: '*');
        $middleware->alias(['role' => \App\Http\Middleware\EnsureRole::class]);
        $middleware->web(append: [\App\Http\Middleware\EnsureActive::class]);
    })
    ->withExceptions(function (Exceptions $exceptions) {})
    ->create();
EOF

COPY <<'EOF' /start.sh
#!/bin/sh
set -e
cd /app
if [ "${#ADMIN_PASSWORD}" -lt 12 ]; then echo "Set ADMIN_PASSWORD (12+ characters)"; exit 1; fi
mkdir -p storage/app/public storage/app/private
if [ -z "$APP_KEY" ]; then
  [ -f storage/app/.app_key ] || php -r 'echo "base64:".base64_encode(random_bytes(32));' > storage/app/.app_key
  export APP_KEY="$(cat storage/app/.app_key)"
fi
php artisan migrate --force
php artisan db:seed --force
[ -e public/storage ] || php artisan storage:link
php artisan schedule:work &
exec frankenphp php-server --listen ":${PORT:-8080}" --root /app/public
EOF

# Staff only: remove public sign-up
RUN sed -i "/'register'/d" routes/auth.php
RUN printf "\n\\\\Illuminate\\\\Support\\\\Facades\\\\Schedule::command('loans:update-penalties')->dailyAt('00:15');\n" >> routes/console.php
RUN npm install && npm run build && rm -f .env && php -l bootstrap/app.php && php -l routes/console.php

ENV APP_NAME="Desert Fist" APP_ENV=production APP_DEBUG=false LOG_CHANNEL=stderr APP_TIMEZONE=Africa/Nairobi
CMD ["sh", "/start.sh"]
