package com.digicert.akamai;

import static com.github.tomakehurst.wiremock.client.WireMock.*;
import static com.github.tomakehurst.wiremock.core.WireMockConfiguration.wireMockConfig;
import static org.junit.jupiter.api.Assertions.*;

import java.net.URI;
import javax.net.ssl.SSLContext;
import com.akamai.edgegrid.signer.ClientCredential;
import com.akamai.edgegrid.signer.apachehttpclient5.ApacheHttpClient5EdgeGridInterceptor;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.github.tomakehurst.wiremock.WireMockServer;
import org.apache.hc.client5.http.impl.classic.HttpClients;
import org.apache.hc.client5.http.impl.io.PoolingHttpClientConnectionManagerBuilder;
import org.apache.hc.client5.http.ssl.NoopHostnameVerifier;
import org.apache.hc.client5.http.ssl.SSLConnectionSocketFactoryBuilder;
import org.apache.hc.core5.ssl.SSLContexts;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

@Tag("integration")
class CpsClientIT {
    private static final ObjectMapper JSON = new ObjectMapper();
    private WireMockServer server;
    private CpsClient client;

    @BeforeEach
    void start() throws Exception {
        server = new WireMockServer(wireMockConfig().bindAddress("127.0.0.1").dynamicPort().dynamicHttpsPort());
        server.start();
        SSLContext ssl = SSLContexts.custom().loadTrustMaterial((chain, authType) -> true).build();
        var sockets = SSLConnectionSocketFactoryBuilder.create().setSslContext(ssl)
                .setHostnameVerifier(NoopHostnameVerifier.INSTANCE).build();
        var manager = PoolingHttpClientConnectionManagerBuilder.create().setSSLSocketFactory(sockets).build();
        ClientCredential credentials = ClientCredential.builder().host("localhost").clientToken("client")
                .clientSecret("secret").accessToken("access").build();
        var http = HttpClients.custom().setConnectionManager(manager)
                .addRequestInterceptorFirst(new ApacheHttpClient5EdgeGridInterceptor(credentials))
                .disableRedirectHandling().disableAutomaticRetries().build();
        client = new CpsClient(URI.create("https://localhost:" + server.httpsPort()), "K-123", http);
    }

    @AfterEach
    void stop() throws Exception {
        if (client != null) client.close();
        if (server != null) server.stop();
    }

    // HTTP boundary

    @Test
    @DisplayName("CPS list and CSR calls send signed requests with the correct paths and media types")
    void listAndCsr() throws Exception {
        server.stubFor(get(urlPathEqualTo("/cps/v2/enrollments"))
                .withQueryParam("contractId", equalTo("K-123"))
                .willReturn(okJson("{\"enrollments\":[]}")));
        server.stubFor(get(urlEqualTo("/cps/v2/enrollments/42/changes/51/input/info/third-party-csr"))
                .willReturn(okJson("{\"csrs\":[{\"keyAlgorithm\":\"RSA\",\"csr\":\"example\"}]}")));
        assertTrue(client.listEnrollments().path("enrollments").isArray());
        assertEquals("RSA", client.getCsrs(42, 51).path("csrs").get(0).path("keyAlgorithm").asText());
        server.verify(getRequestedFor(urlPathEqualTo("/cps/v2/enrollments"))
                .withQueryParam("contractId", equalTo("K-123"))
                .withHeader("Accept", equalTo("application/vnd.akamai.cps.enrollments.v11+json"))
                .withHeader("Authorization", matching("EG1-HMAC-SHA256 .*")));
        server.verify(getRequestedFor(urlEqualTo("/cps/v2/enrollments/42/changes/51/input/info/third-party-csr"))
                .withHeader("Accept", equalTo("application/vnd.akamai.cps.csr.v2+json")));
    }

    @Test
    @DisplayName("Change and deployment lookups use the selected enrollment and network")
    void changeAndDeployment() throws Exception {
        server.stubFor(get(urlEqualTo("/cps/v2/enrollments/42")).willReturn(okJson("{\"id\":42}")));
        server.stubFor(get(urlEqualTo("/cps/v2/enrollments/42/changes/51")).willReturn(okJson("{\"statusInfo\":{}}")));
        server.stubFor(get(urlEqualTo("/cps/v2/enrollments/42/deployments/staging")).willReturn(okJson("{\"primaryCertificate\":{}}")));
        server.stubFor(get(urlEqualTo("/cps/v2/enrollments/42/deployments/production")).willReturn(okJson("{\"primaryCertificate\":{}}")));
        assertEquals(42, client.getEnrollment(42).path("id").asInt());
        assertTrue(client.getChange(42, 51).path("statusInfo").isObject());
        assertTrue(client.getDeployment(42, false).path("primaryCertificate").isObject());
        assertTrue(client.getDeployment(42, true).path("primaryCertificate").isObject());
        server.verify(getRequestedFor(urlEqualTo("/cps/v2/enrollments/42/changes/51"))
                .withHeader("Accept", equalTo("application/vnd.akamai.cps.change.v2+json")));
        server.verify(getRequestedFor(urlEqualTo("/cps/v2/enrollments/42/deployments/staging"))
                .withHeader("Accept", equalTo("application/vnd.akamai.cps.deployment.v8+json")));
        server.verify(getRequestedFor(urlEqualTo("/cps/v2/enrollments/42/deployments/production"))
                .withHeader("Accept", equalTo("application/vnd.akamai.cps.deployment.v8+json")));
    }

    @Test
    @DisplayName("Enrollment creation and upload preserve JSON values and CPS media types")
    void writesRequests() throws Exception {
        server.stubFor(post(urlPathEqualTo("/cps/v2/enrollments")).willReturn(okJson("{\"enrollment\":\"/cps/v2/enrollments/42\"}")));
        server.stubFor(post(urlEqualTo("/cps/v2/enrollments/42/changes/51/input/update/third-party-cert-and-trust-chain"))
                .willReturn(okJson("{\"change\":\"/cps/v2/enrollments/42/changes/52\"}")));
        client.createEnrollment(JSON.createObjectNode().put("certificateType", "third-party").put("example", "quoted \"value\""));
        var payload = JSON.createObjectNode();
        payload.putArray("certificatesAndTrustChains").addObject()
                .put("certificate", "leaf\nvalue").put("keyAlgorithm", "RSA").put("trustChain", "chain");
        assertTrue(client.uploadCertificate(42, 51, payload).path("change").asText().endsWith("/52"));
        server.verify(postRequestedFor(urlPathEqualTo("/cps/v2/enrollments"))
                .withQueryParam("contractId", equalTo("K-123"))
                .withHeader("Content-Type", containing("application/vnd.akamai.cps.enrollment.v12+json"))
                .withRequestBody(equalToJson("{\"certificateType\":\"third-party\",\"example\":\"quoted \\\"value\\\"\"}")));
        server.verify(postRequestedFor(urlEqualTo("/cps/v2/enrollments/42/changes/51/input/update/third-party-cert-and-trust-chain"))
                .withHeader("Accept", equalTo("application/vnd.akamai.cps.change-id.v1+json"))
                .withHeader("Content-Type", containing("application/vnd.akamai.cps.certificate-and-trust-chain.v2+json"))
                .withRequestBody(equalToJson(payload.toString())));
    }

    @Test
    @DisplayName("HTTP errors are explicit and writes are never automatically retried")
    void errorsAndNoRetries() {
        server.stubFor(post(urlPathEqualTo("/cps/v2/enrollments")).willReturn(aResponse().withStatus(500).withBody("sensitive details")));
        CpsException error = assertThrows(CpsException.class, () -> client.createEnrollment(JSON.createObjectNode()));
        assertEquals(500, error.getStatusCode());
        assertFalse(error.getMessage().contains("sensitive"));
        server.verify(1, postRequestedFor(urlPathEqualTo("/cps/v2/enrollments")));
        server.stubFor(get(urlPathEqualTo("/cps/v2/enrollments")).willReturn(aResponse().withStatus(401)));
        assertEquals(401, assertThrows(CpsException.class, () -> client.listEnrollments()).getStatusCode());
    }

    @Test
    @DisplayName("Invalid IDs, redirects, and non-object JSON fail")
    void rejectsInvalidResponses() {
        assertThrows(IllegalArgumentException.class, () -> client.getCsrs(0, 1));
        server.stubFor(get(urlPathEqualTo("/cps/v2/enrollments")).willReturn(aResponse().withStatus(302).withHeader("Location", "https://example.com")));
        assertEquals(302, assertThrows(CpsException.class, () -> client.listEnrollments()).getStatusCode());
        server.stubFor(get(urlPathEqualTo("/cps/v2/enrollments")).willReturn(okJson("[]")));
        assertThrows(CpsException.class, () -> client.listEnrollments());
    }
}
