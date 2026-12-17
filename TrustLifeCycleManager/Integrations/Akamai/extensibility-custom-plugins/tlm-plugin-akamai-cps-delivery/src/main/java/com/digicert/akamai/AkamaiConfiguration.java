package com.digicert.akamai;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;

@JsonIgnoreProperties(ignoreUnknown = true)
public class AkamaiConfiguration {
    private String host;
    private String contractId;
    private String clientToken;
    private String clientSecret;
    private String accessToken;

    public String getHost() { return host; }
    public void setHost(String host) { this.host = host; }
    public String getContractId() { return contractId; }
    public void setContractId(String contractId) { this.contractId = contractId; }
    public String getClientToken() { return clientToken; }
    public void setClientToken(String clientToken) { this.clientToken = clientToken; }
    public String getClientSecret() { return clientSecret; }
    public void setClientSecret(String clientSecret) { this.clientSecret = clientSecret; }
    public String getAccessToken() { return accessToken; }
    public void setAccessToken(String accessToken) { this.accessToken = accessToken; }

    void validate() {
        if (host == null || !host.matches("(?i)[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\\.luna\\.akamaiapis\\.net")) {
            throw new IllegalArgumentException("EdgeGrid host must be an Akamai luna.akamaiapis.net hostname");
        }
        if (contractId == null || !contractId.matches("[A-Za-z0-9._-]{1,128}")) {
            throw new IllegalArgumentException("A valid Akamai contract ID is required");
        }
        if (clientToken == null || clientToken.isBlank() || clientSecret == null || clientSecret.isBlank()
                || accessToken == null || accessToken.isBlank()) {
            throw new IllegalArgumentException("All EdgeGrid credentials are required");
        }
    }
}
