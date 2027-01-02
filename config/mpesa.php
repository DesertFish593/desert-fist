<?php

return [
    'env' => env('MPESA_ENV', 'sandbox'),
    'consumer_key' => env('MPESA_CONSUMER_KEY'),
    'consumer_secret' => env('MPESA_CONSUMER_SECRET'),
    'passkey' => env('MPESA_PASSKEY'),
    'shortcode' => env('MPESA_SHORTCODE', '174379'),
    'store_number' => env('MPESA_STORE_NUMBER', '1493785'),
    'till_number' => env('MPESA_TILL_NUMBER', '1966821'),
    'callback_url' => env('MPESA_CALLBACK_URL'),
    'b2c_shortcode' => env('MPESA_B2C_SHORTCODE'),
    'b2c_initiator' => env('MPESA_B2C_INITIATOR'),
    'b2c_security_credential' => env('MPESA_B2C_SECURITY_CREDENTIAL'),
    'b2c_result_url' => env('MPESA_B2C_RESULT_URL'),
    'b2c_timeout_url' => env('MPESA_B2C_TIMEOUT_URL'),
];
