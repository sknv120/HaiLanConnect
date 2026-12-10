package com.hailan.connect.web;

public final class ApiResponse {

    private final boolean ok;
    private final int code;
    private final String message;
    private final Object data;

    private ApiResponse(boolean ok, int code, String message, Object data) {
        this.ok = ok;
        this.code = code;
        this.message = message;
        this.data = data;
    }

    public static ApiResponse success(Object data) {
        return new ApiResponse(true, 200, "OK", data);
    }

    public static ApiResponse success(String message, Object data) {
        return new ApiResponse(true, 200, message, data);
    }

    public static ApiResponse error(int code, String message) {
        return new ApiResponse(false, code, message, null);
    }

    public boolean isOk() {
        return ok;
    }

    public int getCode() {
        return code;
    }

    public String getMessage() {
        return message;
    }

    public Object getData() {
        return data;
    }
}
