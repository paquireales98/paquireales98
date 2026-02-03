% Parámetros (ajusta estos valores a tu caso)
theta_FC = 0.30;   % theta en capacidad de campo
theta_t  = 0.25;   % theta umbral de estrés
theta_WP = 0.10;   % theta en punto de marchitez

R_RAW = 40;        % mm, fin de AFD
R_TAW = 100;       % mm, fin de ADT (agotamiento total)

% Eje de Reserva R
R = linspace(0, R_TAW, 200);

% Ks según FAO (lineal entre D_AFD y D_ADT)
Ks = ones(size(R));
idx = R >= 0 & R <= R_RAW;
Ks(idx) = 1+(1/R_RAW).*(R(idx) - R_RAW);
Ks(R > R_TAW) = 0;

% Gráfico
figure; hold on; box on;
plot(R, Ks, 'b', 'LineWidth', 2);

% Límites y etiquetas
xlim([0 R_TAW]);
ylim([0 1.05]);
xlabel('R: agotamiento en la zona radicular');
ylabel('K_s');
title('Coeficiente de estrés hídrico K_s');

% Líneas y textos para AFD y ADT
plot([R_RAW R_RAW], [0 1], 'k--');
text(R_RAW, -0.05, 'R_{RAW}', 'HorizontalAlignment', 'center');
text((R_TAW), -0.05, 'R_{TAW}', 'HorizontalAlignment', 'center');

% Opcional: marcar los thetas en un eje superior (si quieres solo el estilo)
ax1 = set(gca,'XTick',[]);
ax2 = axes('Position', ax1.Position,...
           'XAxisLocation','top',...
           'YAxisLocation','right',...
           'Color','none',...
           'XLim',[theta_FC theta_WP],...
           'YLim',[0 1.05],...
           'YTick',[]);
xlabel(ax2, '\theta : contenido de humedad en el suelo');
set(ax2, 'XDir','reverse');  % para que theta_FC quede a la izquierda