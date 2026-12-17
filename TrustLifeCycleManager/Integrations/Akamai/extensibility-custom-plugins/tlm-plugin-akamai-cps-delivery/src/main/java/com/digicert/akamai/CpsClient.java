package com.digicert.akamai;

import java.io.IOException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.Objects;

import org.apache.hc.client5.http.classic.methods.HttpGet;
import org.apache.hc.client5.http.classic.methods.HttpPost;
import org.apache.hc.client5.http.classic.methods.HttpUriRequestBase;
import org.apache.hc.client5.http.config.ConnectionConfig;
import org.apache.hc.client5.http.config.RequestConfig;
import org.apache.hc.client5.http.impl.classic.CloseableHttpClient;
import org.apache.hc.client5.http.impl.classic.HttpClients;
import org.apache.hc.client5.http.impl.io.PoolingHttpClientConnectionManagerBuilder;
import org.apache.hc.core5.http.ContentType;
import org.apache.hc.core5.http.io.entity.StringEntity;
import org.apache.hc.core5.util.Timeout;

import com.akamai.edgegrid.signer.ClientCredential;
import com.akamai.edgegrid.signer.apachehttpclient5.ApacheHttpClient5EdgeGridInterceptor;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

public class CpsClient implements AutoCloseable {
    private static final ObjectMapper JSON = new ObjectMapper();
    private static final int MAX_RESPONSE_BYTES = 2 * 1024 * 1024;
    private final URI base;
    private final String contractId;
    private final CloseableHttpClient http;

    public CpsClient(AkamaiConfiguration config) {
        Objects.requireNonNull(config, "configuration").validate();
        ClientCredential credentials = ClientCredential.builder()
                .host(config.getHost()).clientToken(config.getClientToken())
                .clientSecret(config.getClientSecret()).accessToken(config.getAccessToken()).build();
        this.base = URI.create("https://" + config.getHost());
        this.contractId = config.getContractId();
        this.http = HttpClients.custom()
                .addRequestInterceptorFirst(new ApacheHttpClient5EdgeGridInterceptor(credentials))
                .setConnectionManager(PoolingHttpClientConnectionManagerBuilder.create()
                        .setDefaultConnectionConfig(ConnectionConfig.custom()
                                .setConnectTimeout(Timeout.ofSeconds(30)).build()).build())
                .setDefaultRequestConfig(RequestConfig.custom()
                        .setConnectionRequestTimeout(Timeout.ofSeconds(30))
                        .setResponseTimeout(Timeout.ofSeconds(60)).build())
                .disableRedirectHandling().disableAutomaticRetries().build();
    }

    CpsClient(URI base, String contractId, CloseableHttpClient http) {
        this.base = base;
        this.contractId = contractId;
        this.http = http;
    }

    public JsonNode listEnrollments() throws IOException {
        return get("/cps/v2/enrollments?contractId=" + contractId,
                "application/vnd.akamai.cps.enrollments.v11+json");
    }

    public JsonNode createEnrollment(ObjectNode enrollment) throws IOException {
        return post("/cps/v2/enrollments?contractId=" + contractId,
                "application/vnd.akamai.cps.enrollment.v12+json",
                "application/vnd.akamai.cps.enrollment-status.v1+json", enrollment);
    }

    public JsonNode getEnrollment(long enrollmentId) throws IOException {
        return get(enrollmentPath(enrollmentId), "application/vnd.akamai.cps.enrollment.v12+json");
    }

    public JsonNode getChange(long enrollmentId, long changeId) throws IOException {
        return get(changePath(enrollmentId, changeId), "application/vnd.akamai.cps.change.v2+json");
    }

    public JsonNode getCsrs(long enrollmentId, long changeId) throws IOException {
        return get(changePath(enrollmentId, changeId) + "/input/info/third-party-csr",
                "application/vnd.akamai.cps.csr.v2+json");
    }

    public JsonNode uploadCertificate(long enrollmentId, long changeId, ObjectNode payload) throws IOException {
        return post(changePath(enrollmentId, changeId) + "/input/update/third-party-cert-and-trust-chain",
                "application/vnd.akamai.cps.certificate-and-trust-chain.v2+json",
                "application/vnd.akamai.cps.change-id.v1+json", payload);
    }

    public JsonNode getDeployment(long enrollmentId, boolean production) throws IOException {
        return get(enrollmentPath(enrollmentId) + "/deployments/" + (production ? "production" : "staging"),
                "application/vnd.akamai.cps.deployment.v8+json");
    }

    private static String enrollmentPath(long id) {
        if (id <= 0) throw new IllegalArgumentException("Enrollment ID must be positive");
        return "/cps/v2/enrollments/" + id;
    }

    private static String changePath(long enrollmentId, long changeId) {
        if (changeId <= 0) throw new IllegalArgumentException("Change ID must be positive");
        return enrollmentPath(enrollmentId) + "/changes/" + changeId;
    }

    private JsonNode get(String path, String accept) throws IOException {
        HttpGet request = new HttpGet(base.resolve(path));
        request.setHeader("Accept", accept);
        return execute(request);
    }

    private JsonNode post(String path, String contentType, String accept, ObjectNode payload) throws IOException {
        Objects.requireNonNull(payload, "payload");
        HttpPost request = new HttpPost(base.resolve(path));
        request.setHeader("Accept", accept);
        request.setEntity(new StringEntity(JSON.writeValueAsString(payload), ContentType.create(contentType, StandardCharsets.UTF_8)));
        return execute(request);
    }

    private JsonNode execute(HttpUriRequestBase request) throws IOException {
        return http.execute(request, response -> {
            int status = response.getCode();
            if (status < 200 || status >= 300) {
                throw new CpsException("Akamai CPS returned HTTP " + status, status);
            }
            if (response.getEntity() == null) throw new CpsException("Akamai CPS returned an empty response", status);
            byte[] body = response.getEntity().getContent().readNBytes(MAX_RESPONSE_BYTES + 1);
            if (body.length > MAX_RESPONSE_BYTES) throw new CpsException("Akamai CPS response is too large", status);
            JsonNode parsed = JSON.readTree(body);
            if (parsed == null || !parsed.isObject()) throw new CpsException("Akamai CPS returned invalid JSON", status);
            return parsed;
        });
    }

    @Override
    public void close() throws IOException {
        http.close();
    }
}
