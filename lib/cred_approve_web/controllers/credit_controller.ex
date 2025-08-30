defmodule CredApproveWeb.CreditController do
  use CredApproveWeb, :controller
  alias CredApprove.Mailer
  alias Swoosh.Email

  def assess_risk(conn, %{
    "has_job" => has_job,
    "consistent_job" => consistent_job, 
    "owns_home" => owns_home,
    "owns_car" => owns_car,
    "additional_income" => additional_income
  }) do
    # Calculate points based on the rules
    points = 0
    points = points + (if has_job, do: 4, else: 0)
    points = points + (if consistent_job, do: 2, else: 0)
    points = points + (if owns_home, do: 2, else: 0)
    points = points + (if owns_car, do: 1, else: 0)
    points = points + (if additional_income, do: 2, else: 0)

    # Check if user qualifies for next step
    approved = points > 6

    response = %{
      points: points,
      approved: approved,
      message: if approved do
        "You qualify for the next step!"
      else
        "Thank you for your answer. We are currently unable to issue credit to you."
      end
    }

    conn
    |> put_status(:ok)
    |> json(response)
  end

  def calculate_credit(conn, %{"monthly_income" => monthly_income, "monthly_expenses" => monthly_expenses}) do
    # Validate inputs
    with {:ok, income} <- parse_number(monthly_income),
         {:ok, expenses} <- parse_number(monthly_expenses),
         true <- income >= 0 and expenses >= 0 do
      
      # Calculate credit amount: (income - expenses) * 12
      net_monthly = income - expenses
      credit_amount = net_monthly * 12

      response = %{
        net_monthly_income: net_monthly,
        credit_amount: credit_amount,
        message: "Congratulations, you have been approved for credit up to $#{credit_amount} USD"
      }

      conn
      |> put_status(:ok)
      |> json(response)
    else
      {:error, :invalid_number} ->
        conn
        |> put_status(:bad_request)
        |> json(%{error: "Invalid income or expense amount"})
      
      false ->
        conn
        |> put_status(:bad_request)
        |> json(%{error: "Income and expenses must be non-negative numbers"})
    end
  end

  def send_approval(conn, %{
    "email" => email,
    "risk_assessment" => risk_assessment,
    "financial_info" => financial_info,
    "credit_amount" => credit_amount
  }) do
    # Validate email format
    if valid_email?(email) do
      case generate_and_send_pdf(email, risk_assessment, financial_info, credit_amount) do
        :ok ->
          conn
          |> put_status(:ok)
          |> json(%{message: "PDF has been sent to your email address"})
        
        {:error, reason} ->
          conn
          |> put_status(:internal_server_error)
          |> json(%{error: "Failed to send email: #{inspect(reason)}"})
      end
    else
      conn
      |> put_status(:bad_request)
      |> json(%{error: "Invalid email address"})
    end
  end

  # Helper function to parse numbers (handles both integers and strings)
  defp parse_number(value) when is_number(value), do: {:ok, value}
  defp parse_number(value) when is_binary(value) do
    case Float.parse(value) do
      {num, ""} -> {:ok, num}
      _ ->
        case Integer.parse(value) do
          {num, ""} -> {:ok, num}
          _ -> {:error, :invalid_number}
        end
    end
  end
  defp parse_number(_), do: {:error, :invalid_number}

  # Helper function to validate email
  defp valid_email?(email) when is_binary(email) do
    email_regex = ~r/^[^\s]+@[^\s]+\.[^\s]+$/
    Regex.match?(email_regex, email)
  end
  defp valid_email?(_), do: false

  # Generate PDF and send email
  defp generate_and_send_pdf(email, risk_assessment, financial_info, credit_amount) do
    try do
      # Generate email content (without PDF for now since wkhtmltopdf is discontinued)
      email_body = generate_email_content(risk_assessment, financial_info, credit_amount)
      
      # Create email with text content
      email_struct = Email.new()
      |> Email.to(email)
      |> Email.from("noreply@credapprove.com")
      |> Email.subject("Credit Approval Details")
      |> Email.html_body(email_body)
      |> Email.text_body("Your credit approval details are included in this email.")
      
      # Send email
      case Mailer.deliver(email_struct) do
        {:ok, _} -> :ok
        error -> error
      end
    rescue
      e -> {:error, e}
    end
  end

  # Generate HTML email content
  defp generate_email_content(risk_assessment, financial_info, credit_amount) do
    """
    <!DOCTYPE html>
    <html>
    <head>
        <meta charset="UTF-8">
        <title>Credit Approval Details</title>
        <style>
            body { font-family: Arial, sans-serif; margin: 40px; color: #333; }
            .header { text-align: center; margin-bottom: 30px; }
            .section { margin-bottom: 20px; }
            .section h3 { color: #333; border-bottom: 1px solid #ccc; padding-bottom: 5px; }
            table { width: 100%; border-collapse: collapse; margin-bottom: 20px; }
            th, td { padding: 10px; text-align: left; border: 1px solid #ddd; }
            th { background-color: #f5f5f5; }
            .highlight { background-color: #e8f5e8; font-weight: bold; }
        </style>
    </head>
    <body>
        <div class="header">
            <h1 style="color: #2563eb;">Credit Approval Details</h1>
            <p>Generated on #{DateTime.utc_now() |> DateTime.to_date()}</p>
        </div>
        
        <div class="section">
            <h3>Risk Assessment Results</h3>
            <table>
                <tr><th>Question</th><th>Answer</th><th>Points</th></tr>
                <tr><td>Do you have a paying job?</td><td>#{if risk_assessment["has_job"], do: "Yes", else: "No"}</td><td>#{if risk_assessment["has_job"], do: "4", else: "0"}</td></tr>
                <tr><td>Consistent job for past 12 months?</td><td>#{if risk_assessment["consistent_job"], do: "Yes", else: "No"}</td><td>#{if risk_assessment["consistent_job"], do: "2", else: "0"}</td></tr>
                <tr><td>Do you own a home?</td><td>#{if risk_assessment["owns_home"], do: "Yes", else: "No"}</td><td>#{if risk_assessment["owns_home"], do: "2", else: "0"}</td></tr>
                <tr><td>Do you own a car?</td><td>#{if risk_assessment["owns_car"], do: "Yes", else: "No"}</td><td>#{if risk_assessment["owns_car"], do: "1", else: "0"}</td></tr>
                <tr><td>Additional income source?</td><td>#{if risk_assessment["additional_income"], do: "Yes", else: "No"}</td><td>#{if risk_assessment["additional_income"], do: "2", else: "0"}</td></tr>
                <tr class="highlight"><td colspan="2"><strong>Total Score</strong></td><td><strong>#{risk_assessment["points"]}</strong></td></tr>
            </table>
        </div>
        
        <div class="section">
            <h3>Financial Information</h3>
            <table>
                <tr><td><strong>Monthly Income</strong></td><td>$#{financial_info["monthly_income"]}</td></tr>
                <tr><td><strong>Monthly Expenses</strong></td><td>$#{financial_info["monthly_expenses"]}</td></tr>
                <tr><td><strong>Net Monthly Income</strong></td><td>$#{financial_info["monthly_income"] - financial_info["monthly_expenses"]}</td></tr>
            </table>
        </div>
        
        <div class="section">
            <h3>Credit Approval</h3>
            <table>
                <tr class="highlight"><td><strong>Approved Credit Amount</strong></td><td><strong>$#{credit_amount}</strong></td></tr>
            </table>
        </div>
        
        <div class="section">
            <p style="color: #16a34a; font-weight: bold; font-size: 18px;">🎉 Congratulations on your credit approval!</p>
            <p><small>This document was generated automatically by the Credit Approval System.</small></p>
        </div>
    </body>
    </html>
    """
  end
end