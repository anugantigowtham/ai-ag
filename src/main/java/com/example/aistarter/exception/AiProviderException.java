package com.example.aistarter.exception;

/** Thrown when the upstream AI provider (Groq) call fails. */
public class AiProviderException extends RuntimeException {

    public AiProviderException(String message, Throwable cause) {
        super(message, cause);
    }
}
