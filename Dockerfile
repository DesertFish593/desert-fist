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
COPY <<'EOF' /tmp/patch2.php
<?php
function sub($f,$a,$b){$s=file_get_contents($f);if(strpos($s,$a)===false){fwrite(STDERR,"patch2 failed: $f $a\n");exit(1);}file_put_contents($f,str_replace($a,$b,$s));}
$L='app/Http/Controllers/LoanController.php';
sub($L,<<<'A'
'period_months'=>'required|integer|min:1','first_due_date'=>'required|date',
A,'');
sub($L,<<<'A'
abort_if($client->is_blacklisted,422,'Blacklisted client cannot apply.');
A,<<<'A'
abort_if($client->is_blacklisted,422,'You have been blacklisted. Request whitelisting.'); $d['period_months']=1; $d['first_due_date']=now()->addDays(30)->toDateString();
A);
sub($L,<<<'A'
abort_if($d['period_months']<$type->period_min_months||$d['period_months']>$type->period_max_months,422,'Period is outside configured limits.');
A,'');
sub($L,<<<'A'
$calc->totals($d['principal'],$type->interest_rate,$d['period_months'],$type->interest_method)
A,<<<'A'
$calc->totals($d['principal'],10,1,'flat')
A);
sub($L,<<<'A'
'interest_rate'=>$type->interest_rate,'interest_method'=>$type->interest_method,
A,<<<'A'
'interest_rate'=>10,'interest_method'=>'flat',
A);
sub($L,<<<'A'
'late_penalty_rate'=>$type->late_penalty_rate,'grace_period_days'=>$type->grace_period_days,
A,<<<'A'
'late_penalty_rate'=>5,'grace_period_days'=>3,
A);
sub('app/Http/Controllers/TransactionController.php',<<<'A'
if(!$loan->schedule()->exists())$calc->buildSchedule($loan);
A,<<<'A'
if(!$loan->schedule()->exists()){$loan->update(['first_due_date'=>\Carbon\Carbon::parse($d['disbursed_at'])->addDays(30)->toDateString()]);$calc->buildSchedule($loan);}
A);
sub('app/Console/Commands/UpdateLoanPenalties.php',<<<'A'
$row->status='Overdue'; $row->save();
A,<<<'A'
$row->status='Overdue'; $row->save(); $loan->total_payable+=$penalty; $loan->balance+=$penalty;
A);
sub('app/Http/Controllers/ClientController.php','public function blacklist(',<<<'A'
public function whitelist(Client $client){$client->update(['is_blacklisted'=>false,'blacklist_reason'=>null]);return back()->with('success','Client whitelisted.');}
 public function blacklist(
A);
sub('routes/web.php',<<<'A'
->name('clients.blacklist');
A,<<<'A'
->name('clients.blacklist'); Route::post('/clients/{client}/whitelist',[ClientController::class,'whitelist'])->middleware('role:Admin,Manager')->name('clients.whitelist');
A);
sub('resources/views/clients/show.blade.php','<div class="flex justify-between mt-6 mb-3">',<<<'A'
@if(auth()->user()->hasRole('Admin','Manager') && $client->is_blacklisted)
<form method="POST" action="{{ route('clients.whitelist',$client) }}">@csrf <button class="green text-white px-4 py-2 rounded-lg">Whitelist client</button></form>
@endif
<div class="flex justify-between mt-6 mb-3">
A);
sub('resources/views/public-apply.blade.php','Repayment period (months)','10% interest, total is 110% of the amount, due in 30 days, 5% late penalty after 3 days grace (enter 1)');
foreach(array_merge(glob('resources/views/*.blade.php'),glob('resources/views/*/*.blade.php')) as $f){$s=file_get_contents($f);$s=str_replace(["@yield('title','Desert Fist') | Desert Fist",'Desert Fist','DESERT FIST'],["@yield('title','Home') | {{ config('app.name') }}","{{ config('app.name') }}","{{ config('app.name') }}"],$s);file_put_contents($f,$s);}
EOF
RUN php /tmp/patch2.php && for f in app/Http/Controllers/*.php app/Services/*.php app/Console/Commands/*.php routes/web.php; do php -l "$f" > /dev/null || exit 1; done
COPY <<'BLADE' /app/resources/views/public-apply-status.blade.php
<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>My Dashboard | {{ config('app.name') }}</title><style>body{font:16px Arial;background:#d6effc;color:#14283a;margin:0;padding:14px}.card{max-width:620px;margin:0 auto 14px;background:#fff;padding:20px;border-radius:14px;border-left:6px solid #ffc247}h1,h2{color:#c21f68}.big{font-size:22px;font-weight:bold;color:#146c3c}a{color:#146c3c}</style></head><body>
@php
$loans = collect();
if ($app->status === 'Approved') {
 $loans = \App\Models\Loan::whereHas('client', function ($q) use ($app) { $q->where('id_number', $app->id_number)->where('phone', $app->phone); })->where('created_at', '>=', $app->created_at)->latest()->get();
}
@endphp
<div class="card"><h1>{{ config('app.name') }}</h1><h2>My Dashboard</h2><p>Welcome, {{ $app->full_name }}</p><p>Application: <b>{{ $app->application_no }}</b></p><p>Amount requested: KES {{ number_format($app->amount_requested,2) }}</p><p>Status:</p><div class="big">{{ $app->status }}</div>
@if($app->admin_note)
<p>Note: {{ $app->admin_note }}</p>
@endif
</div>
<div class="card"><h2>My loans</h2>
@forelse($loans as $loan)
<p><b>{{ $loan->loan_no }}</b>: {{ $loan->status }}<br>Borrowed: KES {{ number_format($loan->principal,2) }}<br>Total to repay: KES {{ number_format($loan->total_payable,2) }}<br>Balance: <span class="big">KES {{ number_format($loan->balance,2) }}</span>
@if($loan->status === 'Active' || $loan->status === 'Defaulted')
<br>Due date: {{ \Carbon\Carbon::parse($loan->first_due_date)->format('d M Y') }}
@endif
</p>
@empty
<p>No loan to show yet.</p>
@endforelse
</div>
<div class="card"><p>Save this page link. It is private: do not share it.</p><a href="{{ route('public-apply.status',['token'=>$app->tracking_token]) }}">Refresh</a></div></body></html>
BLADE
COPY <<'BLADE' /app/resources/views/disbursements.blade.php
@extends('layouts.app') @section('title','Disbursement') @section('content')
<h1 class="text-2xl font-bold mb-4">Waiting for disbursement</h1>
@forelse(\App\Models\Loan::with('client')->where('status','Approved')->latest()->get() as $loan)
<div class="card p-4 mb-3"><b>{{ $loan->loan_no }}</b> · {{ $loan->client->full_name ?? '' }} · KES {{ number_format($loan->principal,2) }}<br><a class="underline" href="{{ route('loans.show',$loan) }}">Open and disburse</a></div>
@empty
<p>No approved loans are waiting.</p>
@endforelse
@endsection
BLADE
COPY <<'PHPFILE' /tmp/patch3.php
<?php
function sub($f,$a,$b){$s=file_get_contents($f);if(strpos($s,$a)===false){fwrite(STDERR,"patch3 failed: $f $a\n");exit(1);}file_put_contents($f,str_replace($a,$b,$s));}
file_put_contents('routes/web.php',<<<'A'
Route::get('/disbursements', function(){ return view('disbursements'); })->middleware(['auth','verified','role:Admin,Manager,Cashier'])->name('disbursements.index');
A,FILE_APPEND);
sub('resources/views/layouts/app.blade.php',<<<'A'
['loans.index','Loans'],
A,<<<'A'
['loans.index','Loans'],['disbursements.index','Disbursement'],
A);
$v='resources/views/public-apply-status.blade.php';
sub($v,'<div class="card"><h2>My loans</h2>',<<<'A'
<div class="card"><h2>My profile</h2><p>Name: {{ $app->full_name }}<br>Phone: {{ $app->phone }}<br>ID: ****{{ substr($app->id_number,-4) }}<br>Employer: {{ $app->employer ?? '-' }}<br>PF number: {{ $app->pf_number ?? '-' }}<br>Purpose: {{ $app->purpose }}</p></div>
<div class="card"><h2>My loans</h2>
A);
sub($v,'@empty',<<<'A'
@foreach($loan->repayments as $p)
<p>Paid KES {{ number_format($p->amount,2) }} on {{ \Carbon\Carbon::parse($p->paid_at)->format('d M Y') }}</p>
@endforeach
@empty
A);
sub($v,'</body>','<script>try{localStorage.setItem("myDashboard",location.pathname)}catch(e){}</script></body>');
sub('resources/views/public-apply.blade.php','</body>','<script>try{var p=localStorage.getItem("myDashboard");if(p&&p.indexOf("/application-status/")===0){var a=document.createElement("a");a.href=p;a.textContent="Go to My Dashboard";a.style.cssText="display:block;text-align:center;padding:14px;margin:8px;background:#146c3c;color:#fff;border-radius:10px";document.body.prepend(a)}}catch(e){}</script></body>');
PHPFILE
RUN php /tmp/patch3.php && php -l routes/web.php
COPY <<'BLADE' /app/resources/views/closed.blade.php
@extends('layouts.app') @section('title','Closed Accounts') @section('content')
<h1 class="text-2xl font-bold mb-4">Closed accounts</h1>
@forelse(\App\Models\Loan::with('client')->whereIn('status',['Completed','Rejected'])->latest('updated_at')->get() as $loan)
<div class="card p-4 mb-3"><b>{{ $loan->loan_no }}</b> · {{ $loan->client->full_name ?? '' }} · KES {{ number_format($loan->principal,2) }}<br>{{ $loan->status === 'Completed' ? 'Paid and closed' : ($loan->rejection_reason ?? 'Rejected') }}<br><a class="underline" href="{{ route('loans.show',$loan) }}">View</a></div>
@empty
<p>No closed accounts yet.</p>
@endforelse
@endsection
BLADE
COPY <<'PHPFILE' /tmp/patch4.php
<?php
function sub($f,$a,$b){$s=file_get_contents($f);if(strpos($s,$a)===false){fwrite(STDERR,"patch4 failed: $f $a\n");exit(1);}file_put_contents($f,str_replace($a,$b,$s));}
file_put_contents('routes/web.php',<<<'A'
Route::get('/closed-accounts', function(){ return view('closed'); })->middleware(['auth','verified'])->name('closed.index');
Route::post('/loans/{loan}/cancel', function(\Illuminate\Http\Request $r, \App\Models\Loan $loan){ abort_unless(in_array($loan->status,['Pending','Approved']),422,'Only loans not yet disbursed can be cancelled.'); $d=$r->validate(['reason'=>'required|string|max:300']); $loan->forceFill(['status'=>'Rejected','rejection_reason'=>'Cancelled by '.$r->user()->name.': '.$d['reason']])->save(); return back()->with('success','Loan cancelled.'); })->middleware(['auth','verified','role:Admin,Manager'])->name('loans.cancel');
A,FILE_APPEND);
sub('resources/views/layouts/app.blade.php',<<<'A'
['loans.index','Loans'],
A,<<<'A'
['loans.index','Loans'],['closed.index','Closed Accounts'],
A);
sub('resources/views/loans/show.blade.php','@endsection',<<<'A'
@if(in_array($loan->status,['Pending','Approved']) && auth()->user()->hasRole('Admin','Manager'))
<form method="POST" action="{{ route('loans.cancel',$loan) }}" class="flex gap-2 mt-4">@csrf <input name="reason" required placeholder="Reason for cancelling" class="border rounded-lg p-2"><button class="bg-blue-700 text-white px-4 py-2 rounded-lg">Cancel loan</button></form>
@endif
@endsection
A);
PHPFILE
RUN php /tmp/patch4.php && php -l routes/web.php
COPY <<'PHPFILE' /app/database/migrations/2026_12_28_000001_create_tickets_table.php
<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;
return new class extends Migration {
 public function up(): void { Schema::create('tickets', function (Blueprint $t) { $t->id(); $t->unsignedBigInteger('application_id')->index(); $t->string('message', 500); $t->string('status', 20)->default('Open'); $t->timestamps(); }); }
 public function down(): void { Schema::dropIfExists('tickets'); }
};
PHPFILE
COPY <<'BLADE' /app/resources/views/tickets.blade.php
@extends('layouts.app') @section('title','Tickets') @section('content')
<h1 class="text-2xl font-bold mb-4">Client tickets</h1>
@forelse(\Illuminate\Support\Facades\DB::table('tickets')->join('public_loan_applications','public_loan_applications.id','=','tickets.application_id')->select('tickets.*','public_loan_applications.full_name','public_loan_applications.phone')->latest('tickets.id')->get() as $t)
<div class="card p-4 mb-3"><b>{{ $t->full_name }}</b> · {{ $t->phone }} · {{ $t->status }}<p>{{ $t->message }}</p>
@if($t->status === 'Open')
<form method="POST" action="{{ route('tickets.close',$t->id) }}">@csrf <button class="bg-blue-700 text-white px-4 py-2 rounded-lg">Mark resolved</button></form>
@endif
</div>
@empty
<p>No tickets.</p>
@endforelse
@endsection
BLADE
COPY <<'PHPFILE' /tmp/patch5.php
<?php
function sub($f,$a,$b){$s=file_get_contents($f);if(strpos($s,$a)===false){fwrite(STDERR,"patch5 failed: $f $a\n");exit(1);}file_put_contents($f,str_replace($a,$b,$s));}
file_put_contents('routes/web.php',<<<'A'
Route::post('/application-status/{token}/ticket', function(\Illuminate\Http\Request $r, $token){ $app=\App\Models\PublicLoanApplication::where('tracking_token',$token)->firstOrFail(); $d=$r->validate(['message'=>'required|string|max:500']); \Illuminate\Support\Facades\DB::table('tickets')->insert(['application_id'=>$app->id,'message'=>$d['message'],'created_at'=>now(),'updated_at'=>now()]); return back(); })->middleware('throttle:5,1')->name('tickets.store');
Route::get('/tickets', function(){ return view('tickets'); })->middleware(['auth','verified','role:Admin,Manager'])->name('tickets.index');
Route::post('/tickets/{id}/close', function($id){ \Illuminate\Support\Facades\DB::table('tickets')->where('id',$id)->update(['status'=>'Resolved','updated_at'=>now()]); return back(); })->middleware(['auth','verified','role:Admin,Manager'])->name('tickets.close');
Route::post('/loans/{loan}/penalty', function(\Illuminate\Http\Request $r, \App\Models\Loan $loan){ abort_unless(in_array($loan->status,['Active','Defaulted']),422,'Penalty applies to disbursed loans only.'); $d=$r->validate(['amount'=>'required|numeric|min:1|max:'.max(1,round($loan->balance*0.05,2))]); $row=$loan->schedule()->orderByDesc('due_date')->firstOrFail(); $row->penalty+=$d['amount']; $row->save(); $loan->total_payable+=$d['amount']; $loan->balance+=$d['amount']; $loan->save(); return back()->with('success','Penalty added.'); })->middleware(['auth','verified','role:Admin,Manager'])->name('loans.penalty');
A,FILE_APPEND);
sub('resources/views/layouts/app.blade.php',<<<'A'
['loans.index','Loans'],
A,<<<'A'
['loans.index','Loans'],['tickets.index','Tickets'],
A);
sub('resources/views/loans/show.blade.php','@endsection',<<<'A'
@if(in_array($loan->status,['Active','Defaulted']) && auth()->user()->hasRole('Admin','Manager'))
<form method="POST" action="{{ route('loans.penalty',$loan) }}" class="flex gap-2 mt-4">@csrf <input name="amount" type="number" step=".01" required placeholder="Penalty (max 5% of balance)" class="border rounded-lg p-2"><button class="bg-red-700 text-white px-4 py-2 rounded-lg">Apply penalty</button></form>
@endif
@endsection
A);
sub('resources/views/clients/show.blade.php','<div class="flex justify-between mt-6 mb-3">',<<<'A'
@if(auth()->user()->hasRole('Admin','Manager') && ! $client->is_blacklisted)
<form method="POST" action="{{ route('clients.blacklist',$client) }}" class="flex gap-2 mt-4">@csrf <input name="blacklist_reason" required placeholder="Reason" class="border rounded-lg p-2"><button class="bg-red-700 text-white px-4 py-2 rounded-lg">Blacklist client</button></form>
@endif
<div class="flex justify-between mt-6 mb-3">
A);
sub('resources/views/public-apply-status.blade.php','<div class="card"><p>Save this page link.',<<<'A'
<div class="card"><h2>Raise a ticket</h2><form method="POST" action="{{ route('tickets.store',$app->tracking_token) }}">@csrf <textarea name="message" required maxlength="500" rows="3" style="width:100%"></textarea><br><button>Send ticket</button></form>
@foreach(\Illuminate\Support\Facades\DB::table('tickets')->where('application_id',$app->id)->latest('id')->get() as $t)
<p>{{ $t->message }} ({{ $t->status }})</p>
@endforeach
</div>
<div class="card"><p>Save this page link.
A);
PHPFILE
RUN php /tmp/patch5.php && php -l routes/web.php
COPY <<'PHPFILE' /app/database/migrations/2026_12_28_000002_admin_username.php
<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;
return new class extends Migration {
 public function up(): void { if (! DB::table('users')->where('email','J.Maina')->exists()) DB::table('users')->where('email','admin@desertfist.local')->update(['email'=>'J.Maina']); }
 public function down(): void {}
};
PHPFILE
COPY <<'BLADE' /app/resources/views/my-password.blade.php
@extends('layouts.app') @section('title','My Password') @section('content')
<h1 class="text-2xl font-bold mb-4">Change my password</h1>
@if($errors->any())
<p class="text-red-700">{{ $errors->first() }}</p>
@endif
<form method="POST" action="{{ route('mypassword.update') }}" class="card p-4 grid gap-2 max-w-md">@csrf
<input type="password" name="current_password" required placeholder="Current password" class="border rounded-lg p-2">
<input type="password" name="password" required placeholder="New password (12+ characters)" class="border rounded-lg p-2">
<input type="password" name="password_confirmation" required placeholder="Repeat new password" class="border rounded-lg p-2">
<button class="bg-blue-700 text-white px-4 py-2 rounded-lg">Save</button></form>
@endsection
BLADE
COPY <<'PHPFILE' /tmp/patch6.php
<?php
function sub($f,$a,$b){$s=file_get_contents($f);if(strpos($s,$a)===false){fwrite(STDERR,"patch6 failed: $f $a\n");exit(1);}file_put_contents($f,str_replace($a,$b,$s));}
sub('database/seeders/DatabaseSeeder.php','admin@desertfist.local','J.Maina');
sub('app/Http/Requests/Auth/LoginRequest.php',<<<'A'
'email' => ['required', 'string', 'email'],
A,<<<'A'
'email' => ['required', 'string'],
A);
sub('resources/views/auth/login.blade.php','type="email"','type="text"');
sub('resources/views/auth/login.blade.php',"__('Email')","__('Username')");
file_put_contents('routes/web.php',<<<'A'
Route::get('/my-password', function(){ return view('my-password'); })->middleware(['auth'])->name('mypassword.edit');
Route::post('/my-password', function(\Illuminate\Http\Request $r){ $d=$r->validate(['current_password'=>'required|current_password','password'=>'required|string|min:12|confirmed']); $r->user()->forceFill(['password'=>\Illuminate\Support\Facades\Hash::make($d['password'])])->save(); return back()->with('success','Password changed.'); })->middleware(['auth','throttle:6,1'])->name('mypassword.update');
A,FILE_APPEND);
sub('resources/views/layouts/app.blade.php',<<<'A'
['loans.index','Loans'],
A,<<<'A'
['loans.index','Loans'],['mypassword.edit','My Password'],
A);
$css='<style>body{background:#eef5fb!important}.card{border-radius:12px!important;box-shadow:0 2px 10px rgba(15,60,100,.10)!important;border-top:3px solid #0f766e}h1,h2{color:#0b3b5c}input,select,textarea{border-radius:8px!important}button{border-radius:8px}</style></head>';
sub('resources/views/layouts/app.blade.php','</head>',$css);
sub('resources/views/layouts/guest.blade.php','</head>','<style>body,body>div{background:linear-gradient(160deg,#0b3b5c,#0f766e)!important}body>div>div:last-child{background:#fff!important;border-radius:16px!important;box-shadow:0 12px 30px rgba(0,0,0,.3)}button{background:#0f766e!important}</style></head>');
sub('resources/views/clients/show.blade.php','<div class="flex justify-between mt-6 mb-3">',<<<'A'
<div class="card p-4 mt-4 overflow-x-auto"><h2 class="font-bold mb-2">Accounts summary</h2><table class="w-full text-sm"><tr class="text-left"><th class="p-2">Account</th><th class="p-2">State</th><th class="p-2">Balance</th></tr>
@foreach(\App\Models\Loan::where('client_id',$client->id)->latest()->get() as $acc)
<tr class="border-t"><td class="p-2"><a class="underline" href="{{ route('loans.show',$acc) }}">{{ $acc->loan_no }}</a></td><td class="p-2">{{ $acc->status }}</td><td class="p-2">KES {{ number_format($acc->balance,2) }}</td></tr>
@endforeach
</table></div>
<div class="flex justify-between mt-6 mb-3">
A);
PHPFILE
RUN php /tmp/patch6.php && php -l routes/web.php
COPY <<'PHPFILE' /tmp/patch7.php
<?php
function sub($f,$a,$b){$s=file_get_contents($f);if(strpos($s,$a)===false){fwrite(STDERR,"patch7 failed: $f $a\n");exit(1);}file_put_contents($f,str_replace($a,$b,$s));}
$v='resources/views/clients/show.blade.php';
sub($v,'<div class="card p-4 mt-4 overflow-x-auto"><h2 class="font-bold mb-2">Accounts summary</h2>',<<<'A'
@php $accs = \App\Models\Loan::with('repayments')->where('client_id',$client->id)->latest()->get(); @endphp
<div class="flex flex-wrap gap-2 mt-4"><a href="#overview" class="border rounded-lg px-3 py-2 bg-white font-bold">Overview</a>
@foreach($accs->whereNotIn('status',['Completed','Rejected']) as $a)
<a href="{{ route('loans.show',$a) }}" class="border rounded-lg px-3 py-2 bg-white">{{ $a->loan_no }} · {{ $a->status }}</a>
@endforeach
<a href="#closed" class="border rounded-lg px-3 py-2 bg-white">Closed accounts ({{ $accs->whereIn('status',['Completed','Rejected'])->count() }})</a></div>
<div class="card p-4 mt-4" id="overview"><h2 class="font-bold mb-2">General</h2><p>ID: {{ $client->id_number }}<br>Phone: {{ $client->phone }}<br>Created: {{ optional($client->created_at)->format('d-m-Y H:i') }}<br>State: {{ $client->is_blacklisted ? 'Blacklisted' : 'Active' }}</p></div>
<div class="card p-4 mt-4" id="closed"><h2 class="font-bold mb-2">Closed accounts</h2>
@forelse($accs->whereIn('status',['Completed','Rejected']) as $a)
<p><a class="underline" href="{{ route('loans.show',$a) }}">{{ $a->loan_no }}</a> · {{ $a->status }} · KES {{ number_format($a->principal,2) }}</p>
@empty
<p>None.</p>
@endforelse
</div>
<div class="card p-4 mt-4"><h2 class="font-bold mb-2">Latest payments</h2>
@forelse($accs->flatMap->repayments->sortByDesc('paid_at')->take(10) as $p)
<p>KES {{ number_format($p->amount,2) }} on {{ \Carbon\Carbon::parse($p->paid_at)->format('d-m-Y') }} ({{ $p->transaction_code }})</p>
@empty
<p>No payments yet.</p>
@endforelse
</div>
<div class="card p-4 mt-4 overflow-x-auto"><h2 class="font-bold mb-2">Accounts summary</h2>
A);
PHPFILE
RUN php /tmp/patch7.php
COPY <<'PHPFILE' /tmp/patch8.php
<?php
function sub($f,$a,$b){$s=file_get_contents($f);if(strpos($s,$a)===false){fwrite(STDERR,"patch8 failed: $f $a\n");exit(1);}file_put_contents($f,str_replace($a,$b,$s));}
foreach(array_merge(glob('resources/views/*.blade.php'),glob('resources/views/*/*.blade.php')) as $f){$s=file_get_contents($f);file_put_contents($f,str_replace([' Microfinance',' MICROFINANCE','MICROFINANCE','Microfinance'],'',$s));}
sub('resources/views/clients/create.blade.php',<<<'A'
,'monthly_salary'=>'Monthly salary (KES)'
A,'');
sub('resources/views/clients/show.blade.php','<div class="flex justify-between mt-6 mb-3">',<<<'A'
<div class="mt-4"><a class="inline-block bg-blue-700 text-white px-4 py-2 rounded-lg" href="{{ route('loans.create') }}">Book loan</a></div>
<div class="flex justify-between mt-6 mb-3">
A);
PHPFILE
RUN php /tmp/patch8.php
RUN find /app/resources/views -name '*.blade.php' -exec sed -i -e 's/@endif@/@endif @/g' -e 's/@endforeach@/@endforeach @/g' -e 's/@else@/@else @/g' {} +
RUN php artisan view:cache && for f in storage/framework/views/*.php; do php -l "$f" > /dev/null || exit 1; done && php artisan view:clear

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
