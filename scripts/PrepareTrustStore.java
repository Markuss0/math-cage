import java.io.InputStream;
import java.io.OutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;
import java.util.Enumeration;

// Public trust anchors only; no private keys are read or written.
public final class PrepareTrustStore {
    public static void main(String[] args) throws Exception {
        char[] password = "changeit".toCharArray();
        KeyStore output = KeyStore.getInstance("PKCS12");
        output.load(null, password);

        Path javaRoots = Path.of(System.getProperty("java.home"), "lib", "security", "cacerts");
        KeyStore javaStore = KeyStore.getInstance(javaRoots.toFile(), password);
        Enumeration<String> aliases = javaStore.aliases();
        while (aliases.hasMoreElements()) {
            String alias = aliases.nextElement();
            Certificate certificate = javaStore.getCertificate(alias);
            if (certificate != null) output.setCertificateEntry("java-" + alias, certificate);
        }

        CertificateFactory certificates = CertificateFactory.getInstance("X.509");
        try (InputStream input = Files.newInputStream(Path.of(args[0]))) {
            int index = 0;
            for (Certificate certificate : certificates.generateCertificates(input)) {
                output.setCertificateEntry("windows-" + index++, certificate);
            }
        }
        try (OutputStream file = Files.newOutputStream(Path.of(args[1]))) {
            output.store(file, password);
        }
        System.out.println("Project trust store prepared with " + output.size() + " public certificates.");
    }
}
