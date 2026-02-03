% Parámetros
tau = 1;              % Ajusta el valor según tu sistema
theta_sat = 0.5;      % Saturación de humedad
theta_FC = 0.4;       % Humedad a capacidad de campo
theta_i = linspace(0.1, 0.5, 500);  % Vector de valores para theta_i
r = 1;
% Calcula la función para cada valor de theta_i
numerador = exp(r*(theta_i - theta_FC)) - 1;
denominador = exp(r*(theta_sat - theta_FC)) - 1;
delta_theta_dt = tau * (theta_sat - theta_FC) .* (numerador ./ denominador);

% Gráfica
figure;
plot(theta_i, delta_theta_dt, 'LineWidth', 2);
xlabel('\theta_i');
ylabel('\Delta\theta_i/\Deltat');
title('Gráfica de la función \Delta\theta_i/\Deltat');
grid on;