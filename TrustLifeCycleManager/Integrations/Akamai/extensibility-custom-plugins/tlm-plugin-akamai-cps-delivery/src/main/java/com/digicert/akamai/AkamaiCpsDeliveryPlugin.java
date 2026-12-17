package com.digicert.akamai;

import java.util.List;
import java.util.Objects;

import com.digicert.tlm.SdkContext;
import com.digicert.tlm.plugin.PluginError;
import com.digicert.tlm.plugin.Response;
import com.digicert.tlm.plugin.WorkflowEntryPoint;
import com.digicert.tlm.plugin.model.PluginConfiguration;
import com.digicert.tlm.workflows.certdelivery.AbstractCertificateDeliveryWorkflow;
import com.fasterxml.jackson.databind.JsonNode;

@WorkflowEntryPoint(name = "AkamaiCpsDeliveryPlugin")
public class AkamaiCpsDeliveryPlugin extends AbstractCertificateDeliveryWorkflow {
    public AkamaiCpsDeliveryPlugin(SdkContext context, PluginConfiguration<AkamaiConfiguration> configuration) {
        super(context);
        Objects.requireNonNull(configuration, "configuration");
    }

    private Response<JsonNode> unsupported(String action) {
        return new Response<>(List.of(new PluginError("NOT_IMPLEMENTED",
                action + " is not available until the TLM delivery workflow contract is verified")));
    }

    @Override
    public Response<JsonNode> generateCsr(JsonNode request) {
        return unsupported("generateCsr");
    }

    @Override
    public Response<JsonNode> installCertificate(JsonNode request) {
        return unsupported("dispatchCertificate");
    }
}
