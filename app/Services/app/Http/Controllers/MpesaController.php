<?php

namespace App\Http\Controllers;

use App\Services\MpesaService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;

class MpesaController extends Controller
{
    public function repay(Request $request, MpesaService $mpesa)
    {
        $data = $request->validate([
            'phone' => ['required', 'string'],
            'amount' => ['required', 'integer', 'min:1'],
            'account' => ['required', 'string'],
