package com.digicert.akamai;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.digicert.tlm.SdkContext;
import com.digicert.tlm.plugin.model.PluginConfiguration;
import com.digicert.tlm.workflows.certdelivery.AbstractCertificateDeliveryWorkflow.Actions;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

class AkamaiCpsDeliveryPluginTest {
    // Delivery action routing

    @Test
    @DisplayName("Delivery actions fail explicitly through the SDK dispatcher")
    void deliveryActionsFailClosed() throws Exception {
        var plugin = new AkamaiCpsDeliveryPlugin(new SdkContext(), new PluginConfiguration<>());
        var csr = plugin.executeAutomationActions(Actions.GENERATE_CSR, null);
        var dispatch = plugin.executeAutomationActions(Actions.DISPATCH_CERTIFICATE, null);
        assertEquals("NOT_IMPLEMENTED", csr.getErrors().get(0).getStatus());
        assertEquals("generateCsr is not available until the TLM delivery workflow contract is verified",
                csr.getErrors().get(0).getMessage());
        assertEquals("NOT_IMPLEMENTED", dispatch.getErrors().get(0).getStatus());
        assertEquals("dispatchCertificate is not available until the TLM delivery workflow contract is verified",
                dispatch.getErrors().get(0).getMessage());
    }

    @Test
    @DisplayName("Automation-only actions are not recognized by the delivery SDK")
    void automationActionsAreNotRouted() {
        assertThrows(NoSuchMethodException.class, () -> Actions.fromString("testConnection"));
        assertThrows(NoSuchMethodException.class, () -> Actions.fromString("refreshConfiguration"));
        assertThrows(NoSuchMethodException.class, () -> Actions.fromString("validateCertificate"));
    }
}
