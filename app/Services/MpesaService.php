<?php

namespace App\Services;

use Illuminate\Support\Facades\Http;

class MpesaService
{
    private function baseUrl(): string
    {
        return config('mpesa.env') === 'production'
            ? 'https://api.safaricom.co.ke'
            : 'https://sandbox.safaricom.co.ke';
    }

    public function accessToken(): string
    {
        $response = Http::withBasicAuth(
            config('mpesa.consumer_key'),
            config('mpesa.consumer_secret')
        )->get($this->baseUrl() . '/oauth/v1/generate', [
            'grant_type' => 'client_credentials',
        ]);

        return $response->json('access_token');
    }

    public function stkPush(string $phone, int $amount, string $account, string $description): array
    {
        $timestamp = now()->format('YmdHis');
        $isProduction = config('mpesa.env') === 'production';

        $shortcode = $isProduction
            ? config('mpesa.store_number')
            : config('mpesa.shortcode');

        $partyB = $isProduction
            ? config('mpesa.till_number')
            : config('mpesa.shortcode');

        $password = base64_encode(
            $shortcode . config('mpesa.passkey') . $timestamp
        );

        return Http::withToken($this->accessToken())
            ->post($this->baseUrl() . '/mpesa/stkpush/v1/processrequest', [
                'BusinessShortCode' => $shortcode,
                'Password' => $password,
                'Timestamp' => $timestamp,
                'TransactionType' => $isProduction
                    ? 'CustomerBuyGoodsOnline'
                    : 'CustomerPayBillOnline',
                'Amount' =>
