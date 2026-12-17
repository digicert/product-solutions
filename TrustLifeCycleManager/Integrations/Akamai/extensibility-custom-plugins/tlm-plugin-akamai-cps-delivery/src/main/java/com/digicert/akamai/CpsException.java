package com.digicert.akamai;

import java.io.IOException;

public class CpsException extends IOException {
    private final int statusCode;

    CpsException(String message, int statusCode) {
        super(message);
        this.statusCode = statusCode;
    }

    public int getStatusCode() {
        return statusCode;
    }
}
