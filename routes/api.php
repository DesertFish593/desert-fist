<?php

use App\Http\Controllers\MpesaController;
use Illuminate\Support\Facades\Route;

Route::post('/mpesa/repay', [MpesaController::class, 'repay']);
Route::post('/mpesa/stk/callback', [MpesaController::class, 'stkCallback']);
Route::post('/mpesa/b2c/result', [MpesaController::class, 'b2cResult']);
Route::post('/mpesa/b2c/timeout', [MpesaController::class, 'b2cTimeout']);
